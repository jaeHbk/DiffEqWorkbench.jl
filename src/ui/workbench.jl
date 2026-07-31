using Makie

const _UI_BG = RGBf(0.965, 0.971, 0.976)
const _UI_PANEL = RGBf(0.995, 0.997, 0.999)
const _UI_INK = RGBf(0.10, 0.13, 0.16)
const _UI_MUTED = RGBf(0.38, 0.43, 0.48)
const _UI_LINE = RGBf(0.80, 0.83, 0.86)
const _UI_BLUE = RGBf(0.08, 0.39, 0.68)
const _UI_GREEN = RGBf(0.10, 0.50, 0.35)
const _UI_ORANGE = RGBf(0.91, 0.43, 0.12)
const _UI_DISABLED = RGBf(0.86, 0.88, 0.90)
const _UI_DISABLED_TEXT = RGBf(0.52, 0.55, 0.58)
const _MAX_MODEL_FIELDS = 10
const _FILE_DIALOG_HOOKS = Ref{Any}((
    open_project = nothing,
    save_project = nothing,
    export_csv = nothing,
))

"""
    configure_file_dialog!(; open_project=nothing, save_project=nothing, export_csv=nothing)

Configure optional native file-dialog callbacks. Each callback may accept the current
path or no arguments, and must return a selected path or `nothing` when cancelled.
When a callback is not configured, the workbench keeps the path textbox workflow.
"""
function configure_file_dialog!(; open_project=nothing, save_project=nothing, export_csv=nothing)
    hooks = (; open_project, save_project, export_csv)
    for (name, hook) in pairs(hooks)
        (hook === nothing || applicable(hook, "") || applicable(hook)) ||
            throw(ArgumentError("$name must be callable with the current path or no arguments"))
    end
    _FILE_DIALOG_HOOKS[] = hooks
    return nothing
end

function _select_file(kind::Symbol, fallback::AbstractString)
    kind in keys(_FILE_DIALOG_HOOKS[]) || throw(ArgumentError("unknown file dialog kind $kind"))
    hook = getproperty(_FILE_DIALOG_HOOKS[], kind)
    hook === nothing && return (:fallback, String(fallback))
    selected = applicable(hook, fallback) ? hook(fallback) : hook()
    selected === nothing && return (:cancelled, nothing)
    path = strip(String(selected))
    isempty(path) && return (:cancelled, nothing)
    return (:selected, abspath(expanduser(path)))
end

mutable struct _AsyncSolveState
    lock::ReentrantLock
    busy::Bool
    generation::UInt
    cancellation::Union{Nothing, Threads.Atomic{Bool}}
    result::Any
    worker::Union{Nothing, Task}
    monitor::Union{Nothing, Task}
end

_AsyncSolveState() =
    _AsyncSolveState(ReentrantLock(), false, 0, nothing, nothing, nothing, nothing)

function _is_busy(state::_AsyncSolveState)
    lock(state.lock) do
        state.busy
    end
end

function _current_result(state::_AsyncSolveState)
    lock(state.lock) do
        state.result
    end
end

function _is_current(state::_AsyncSolveState, generation::UInt)
    lock(state.lock) do
        generation == state.generation
    end
end

function _clear_result!(state::_AsyncSolveState)
    lock(state.lock) do
        state.result = nothing
    end
    return nothing
end

function _invalidate_solve!(state::_AsyncSolveState; cancel_running::Bool=false)
    lock(state.lock) do
        state.result = nothing
        state.generation += 1
        if cancel_running && state.cancellation !== nothing
            state.cancellation[] = true
        end
        return state.busy
    end
end

function _request_cancel!(state::_AsyncSolveState)
    lock(state.lock) do
        state.busy || return false
        state.cancellation === nothing || (state.cancellation[] = true)
        return true
    end
end

function _begin_solve!(state::_AsyncSolveState)
    lock(state.lock) do
        state.busy && return nothing
        state.busy = true
        state.result = nothing
        state.generation += 1
        cancellation = Threads.Atomic{Bool}(false)
        state.cancellation = cancellation
        return (state.generation, cancellation)
    end
end

function _finish_solve!(state::_AsyncSolveState, generation::UInt, outcome, cancellation)
    lock(state.lock) do
        current = generation == state.generation
        cancelled = cancellation[]
        state.busy = false
        state.cancellation = nothing
        state.worker = nothing
        state.monitor = nothing
        state.result = current && !cancelled && first(outcome) == :result ? last(outcome) : nothing
        return (current, cancelled)
    end
end

function _abort_solve!(state::_AsyncSolveState, generation::UInt, cancellation)
    cancellation[] = true
    lock(state.lock) do
        generation == state.generation || return false
        state.busy = false
        state.cancellation = nothing
        state.result = nothing
        state.worker = nothing
        state.monitor = nothing
        return true
    end
end

function _start_background_solve!(
    state::_AsyncSolveState,
    solve::Function;
    onbusy::Function=() -> nothing,
    onprogress::Function=(_, _) -> nothing,
    oncomplete::Function=_ -> nothing,
    oncancel::Function=() -> nothing,
    onerror::Function=(_, _) -> nothing,
    onstale::Function=() -> nothing,
    onfinish::Function=() -> nothing,
)
    run = _begin_solve!(state)
    run === nothing && return nothing
    generation, cancellation = run
    try
        onbusy()
    catch
        _abort_solve!(state, generation, cancellation)
        rethrow()
    end

    updates = Channel{Tuple{Float64, String}}(64)
    outcome = Channel{Tuple{Symbol, Any}}(1)
    callback_failure = Ref{Any}(nothing)
    progress = function (fraction, message)
        put!(updates, (clamp(Float64(fraction), 0.0, 1.0), String(message)))
        return nothing
    end
    cancelled() = cancellation[]

    worker = Threads.@spawn begin
        try
            put!(outcome, (:result, solve(cancelled, progress)))
        catch error
            put!(outcome, (:error, (error, catch_backtrace())))
        end
    end
    lock(state.lock) do
        state.worker = worker
    end

    monitor = @async begin
        publish_progress = function (fraction, message)
            callback_failure[] === nothing || return nothing
            _is_current(state, generation) || return nothing
            try
                onprogress(fraction, message)
            catch error
                callback_failure[] = (error, catch_backtrace())
                cancellation[] = true
            end
            return nothing
        end

        while !isready(outcome)
            while isready(updates)
                fraction, message = take!(updates)
                publish_progress(fraction, message)
            end
            sleep(0.01)
        end
        while isready(updates)
            fraction, message = take!(updates)
            publish_progress(fraction, message)
        end

        completed = take!(outcome)
        wait(worker)
        current, was_cancelled = _finish_solve!(state, generation, completed, cancellation)
        try
            if callback_failure[] !== nothing
                error, backtrace = callback_failure[]
                onerror(error, backtrace)
            elseif !current
                onstale()
            elseif was_cancelled
                oncancel()
            elseif first(completed) == :result
                oncomplete(last(completed))
            else
                error, backtrace = last(completed)
                onerror(error, backtrace)
            end
        finally
            onfinish()
        end
    end
    lock(state.lock) do
        state.monitor = monitor
    end
    errormonitor(monitor)
    return monitor
end

_property(x, names::Tuple) = begin
    for name in names
        hasproperty(x, name) && return getproperty(x, name)
    end
    nothing
end

function _example_items()
    raw = examples()
    entries = if raw isa AbstractDict || raw isa NamedTuple
        collect(pairs(raw))
    elseif raw isa AbstractVector || raw isa Tuple
        collect(raw)
    else
        [raw]
    end

    map(enumerate(entries)) do (i, entry)
        if entry isa Pair
            string(first(entry)) => last(entry)
        elseif entry isa Tuple && length(entry) == 2 && first(entry) isa AbstractString
            string(first(entry)) => last(entry)
        else
            fallback = "Example $i"
            name = hasproperty(entry, :name) ? string(getproperty(entry, :name)) : fallback
            name => entry
        end
    end
end

function _model_kind(model)
    model isa ODEModel && return "ODE initial value problem"
    model isa Poisson2DModel && return "Poisson equation (2D)"
    string(nameof(typeof(model)))
end

_is_editable(value) =
    value isa Union{Number, AbstractString, Symbol, Bool} ||
    (value isa Tuple && all(x -> x isa Union{Number, AbstractString, Symbol, Bool}, value)) ||
    (value isa AbstractVector && all(x -> x isa Union{Number, AbstractString, Symbol, Bool}, value)) ||
    (value isa AbstractDict && all(x -> x isa Number, values(value)))

function _field_text(value)
    if value isa AbstractDict
        join((string(k, "=", v) for (k, v) in pairs(value)), ", ")
    elseif value isa Tuple || value isa AbstractVector
        join(string.(value), ", ")
    else
        string(value)
    end
end

function _tokens(text)
    source = strip(String(text))
    if startswith(source, "[") && endswith(source, "]")
        source = source[nextind(source, firstindex(source)):prevind(source, lastindex(source))]
    end

    tokens = String[]
    depth = 0
    start = firstindex(source)
    for index in eachindex(source)
        character = source[index]
        character in ('(', '[') && (depth += 1)
        character in (')', ']') && (depth -= 1)
        depth >= 0 || throw(ArgumentError("unbalanced parentheses"))
        if character == ',' && depth == 0
            token = strip(source[start:prevind(source, index)])
            isempty(token) || push!(tokens, token)
            start = nextind(source, index)
        end
    end
    depth == 0 || throw(ArgumentError("unbalanced parentheses"))
    if start <= lastindex(source)
        token = strip(source[start:lastindex(source)])
        isempty(token) || push!(tokens, token)
    end
    return tokens
end

function _parse_scalar(text, old)
    old isa AbstractString && return String(text)
    old isa Symbol && return Symbol(strip(text))
    old isa Bool && begin
        value = lowercase(strip(text))
        value in ("true", "1", "yes") && return true
        value in ("false", "0", "no") && return false
        throw(ArgumentError("expected true or false"))
    end
    old isa Integer && return parse(typeof(old), strip(text))
    old isa AbstractFloat && return parse(typeof(old), strip(text))
    old isa Number && return convert(typeof(old), parse(Float64, strip(text)))
    throw(ArgumentError("unsupported field type $(typeof(old))"))
end

function _parse_field(text, old)
    if old isa Tuple
        parts = _tokens(text)
        length(parts) == length(old) || throw(ArgumentError("expected $(length(old)) values"))
        return convert(typeof(old), Tuple(_parse_scalar(parts[i], old[i]) for i in eachindex(old)))
    elseif old isa AbstractVector
        isempty(old) && return String.(_tokens(text))
        parsed = [_parse_scalar(part, first(old)) for part in _tokens(text)]
        return convert(typeof(old), parsed)
    elseif old isa AbstractDict
        parsed = empty(old)
        for token in _tokens(text)
            pair = split(token, '='; limit = 2)
            length(pair) == 2 || throw(ArgumentError("use key=value for parameters"))
            key = keytype(old) <: Symbol ? Symbol(strip(pair[1])) : convert(keytype(old), strip(pair[1]))
            value = parse(valtype(old), strip(pair[2]))
            parsed[key] = value
        end
        return parsed
    end
    _parse_scalar(text, old)
end

function _editable_fields(model)
    [(name, getproperty(model, name)) for name in propertynames(model)
     if name != :schema_version && _is_editable(getproperty(model, name))]
end

function _rebuild_model(model, editors)
    replacements = Dict(name => _parse_field(text, old) for (name, text, old) in editors)
    copy = deepcopy(model)
    if ismutabletype(typeof(copy))
        for (name, value) in replacements
            setproperty!(copy, name, value)
        end
        return copy
    end

    values = map(fieldnames(typeof(model))) do name
        get(replacements, name, getfield(model, name))
    end
    try
        typeof(model)(values...)
    catch error
        throw(ArgumentError(
            "cannot rebuild $(nameof(typeof(model))) from edited fields; " *
            "provide its positional constructor ($(sprint(showerror, error)))"
        ))
    end
end

function _validation_message(report)
    report === nothing && return nothing
    report === true && return nothing
    report === false && return "Model validation failed"
    report isa AbstractString && return isempty(report) ? nothing : report
    if report isa AbstractVector
        errors = filter(report) do issue
            !hasproperty(issue, :level) || getproperty(issue, :level) == :error
        end
        return isempty(errors) ? nothing : join(string.(errors), "\n")
    end
    if hasproperty(report, :valid) && getproperty(report, :valid)
        return nothing
    end
    for key in (:errors, :messages, :issues)
        if hasproperty(report, key)
            messages = getproperty(report, key)
            isempty(messages) || return join(string.(messages), "\n")
        end
    end
    nothing
end

_result_succeeded(result) =
    !hasproperty(result, :stats) ||
    !hasproperty(getproperty(result, :stats), :success) ||
    getproperty(getproperty(result, :stats), :success)

function _result_failure_message(result)
    hasproperty(result, :stats) || return "Solver stopped before completing"
    stats = getproperty(result, :stats)
    diagnostics = hasproperty(stats, :diagnostics) ? getproperty(stats, :diagnostics) : String[]
    return isempty(diagnostics) ?
           "Solver stopped before completing" :
           "Solver stopped: $(join(diagnostics, "; "))"
end

function _save_project(model, path)
    applicable(save_project, path, model) && return save_project(path, model)
    applicable(save_project, model, path) && return save_project(model, path)
    throw(MethodError(save_project, (path, model)))
end

function _export_csv(result, path)
    applicable(export_result_csv, path, result) && return export_result_csv(path, result)
    applicable(export_result_csv, result, path) && return export_result_csv(result, path)
    throw(MethodError(export_result_csv, (path, result)))
end

function _series_data(result)
    t = _property(result, (:t, :times, :time))
    state = _property(result, (:u, :values, :solution))
    state !== nothing && hasproperty(state, :u) && (state = getproperty(state, :u))
    t === nothing && hasproperty(_property(result, (:solution,)), :t) &&
        (t = getproperty(getproperty(result, :solution), :t))
    (t === nothing || state === nothing) && throw(ArgumentError("ODE result needs time and state data"))

    times = collect(t)
    matrix = if state isa AbstractMatrix
        size(state, 2) == length(times) ? Matrix(state) :
        size(state, 1) == length(times) ? permutedims(state) :
        throw(ArgumentError("state matrix does not match the time vector"))
    elseif state isa AbstractVector && !isempty(state) && first(state) isa AbstractVector
        reduce(hcat, state)
    elseif state isa AbstractVector
        reshape(collect(state), 1, :)
    else
        throw(ArgumentError("unsupported ODE state representation $(typeof(state))"))
    end
    names = _property(result, (:states, :variables, :names, :labels))
    labels = names === nothing ? ["u$i" for i in axes(matrix, 1)] : string.(collect(names))
    times, matrix, labels
end

function _field_data(result)
    x = _property(result, (:x, :xs, :xgrid))
    y = _property(result, (:y, :ys, :ygrid))
    values = _property(result, (:values, :u, :field, :z))
    (x === nothing || y === nothing || values === nothing) &&
        throw(ArgumentError("field result needs x, y, and values"))
    xs, ys, zs = collect(x), collect(y), Matrix(values)
    if size(zs) == (length(xs), length(ys))
        nothing
    elseif size(zs) == (length(ys), length(xs))
        zs = permutedims(zs)
    else
        throw(ArgumentError("field dimensions do not match x and y coordinates"))
    end
    xs, ys, zs
end

function _clear_legend!(legend_ref)
    legend_ref === nothing && return nothing
    legend = legend_ref[]
    legend === nothing || delete!(legend)
    legend_ref[] = nothing
    return nothing
end

function _reset_plots!(line_axis, detail_axis; legend_ref = nothing)
    _clear_legend!(legend_ref)
    empty!(line_axis)
    empty!(detail_axis)
    line_axis.aspect = nothing
    detail_axis.aspect = nothing
    return nothing
end

function _plot_result!(line_axis, detail_axis, result; legend_ref = nothing)
    _reset_plots!(line_axis, detail_axis; legend_ref)
    if result isa ODEResult || _property(result, (:t, :times, :time)) !== nothing
        times, states, labels = _series_data(result)
        line_axis.title = "Solution"
        line_axis.xlabel = "Time"
        line_axis.ylabel = "State"
        detail_axis.title = size(states, 1) > 1 ? "Phase portrait" : "State rate"
        detail_axis.xlabel = size(states, 1) > 1 ? labels[1] : "Time"
        detail_axis.ylabel = size(states, 1) > 1 ? labels[2] : labels[1]
        colors = Makie.wong_colors()
        for i in axes(states, 1)
            lines!(line_axis, times, vec(states[i, :]);
                color = colors[mod1(i, length(colors))], linewidth = 2.2, label = labels[i])
        end
        if legend_ref !== nothing
            legend_ref[] = axislegend(line_axis; position = :rt, framevisible = false)
        end
        if size(states, 1) > 1
            lines!(detail_axis, vec(states[1, :]), vec(states[2, :]);
                color = _UI_ORANGE, linewidth = 2.2)
        else
            rates = diff(vec(states[1, :])) ./ diff(times)
            detail_axis.title = "Estimated state rate"
            detail_axis.xlabel = "Time"
            detail_axis.ylabel = "d$(labels[1])/dt"
            lines!(detail_axis, times[2:end], rates; color = _UI_ORANGE, linewidth = 2.2)
        end
    elseif result isa FieldResult || _property(result, (:field, :z, :xgrid)) !== nothing
        xs, ys, values = _field_data(result)
        line_axis.title = "Scalar field"
        line_axis.xlabel = "x"
        line_axis.ylabel = "y"
        detail_axis.title = "Contours"
        detail_axis.xlabel = "x"
        detail_axis.ylabel = "y"
        heatmap!(line_axis, xs, ys, values; colormap = :viridis)
        contour!(detail_axis, xs, ys, values; colormap = :plasma, linewidth = 1.8, labels = true)
        detail_axis.aspect = DataAspect()
        line_axis.aspect = DataAspect()
    else
        throw(ArgumentError("unsupported result type $(typeof(result))"))
    end
    autolimits!(line_axis)
    autolimits!(detail_axis)
    nothing
end

function _path_value(textbox)
    value = textbox.displayed_string[]
    isempty(strip(value)) && (value = something(textbox.stored_string[], ""))
    abspath(expanduser(strip(value)))
end

function _set_button_enabled!(
    button,
    enabled::Bool;
    color=_UI_PANEL,
    hover=color,
    labelcolor=_UI_INK,
)
    button.buttoncolor[] = enabled ? color : _UI_DISABLED
    button.buttoncolor_hover[] = enabled ? hover : _UI_DISABLED
    button.buttoncolor_active[] = enabled ? hover : _UI_DISABLED
    button.labelcolor[] = enabled ? labelcolor : _UI_DISABLED_TEXT
    button.labelcolor_hover[] = enabled ? labelcolor : _UI_DISABLED_TEXT
    button.labelcolor_active[] = enabled ? labelcolor : _UI_DISABLED_TEXT
    return nothing
end

"""
    build_workbench(; initial_model=nothing) -> Figure

Build the backend-neutral native Makie workbench. A Makie backend must be activated
by the caller before the figure is displayed.
"""
function build_workbench(; initial_model = nothing)
    items = _example_items()
    if initial_model === nothing
        isempty(items) && throw(ArgumentError("examples() returned no models; pass initial_model"))
        initial_model = last(first(items))
    elseif !any(item -> isequal(last(item), initial_model), items)
        pushfirst!(items, "Current model" => initial_model)
    end

    fig = Figure(
        size = (1280, 820),
        backgroundcolor = _UI_BG,
        fontsize = 14,
        figure_padding = 18,
    )
    header = GridLayout(fig[1, 1:2]; tellheight = true)
    Label(header[1, 1], "DiffEq Workbench";
        fontsize = 25, font = :bold, color = _UI_INK, halign = :left)
    Label(header[2, 1], "Native numerical modeling workspace";
        fontsize = 13, color = _UI_MUTED, halign = :left)
    Label(header[1:2, 2], "JULIA  |  SCIML + GRIDAP";
        fontsize = 12, color = _UI_BLUE, halign = :right)
    colsize!(header, 1, Relative(0.72))

    controls = GridLayout(fig[2, 1]; tellwidth = true, valign = :top)
    plots = GridLayout(fig[2, 2]; tellwidth = false, tellheight = false)
    colsize!(fig.layout, 1, Fixed(410))
    colgap!(fig.layout, 20)
    rowgap!(fig.layout, 16)

    Label(controls[1, 1:2], "PROBLEM";
        fontsize = 12, font = :bold, color = _UI_MUTED, halign = :left)
    Label(controls[2, 1], "Example"; color = _UI_INK, halign = :left)
    menu_options = [(first(item), i) for (i, item) in enumerate(items)]
    initial_index = something(findfirst(item -> isequal(last(item), initial_model), items), 1)
    example_menu = Menu(controls[2, 2];
        options = menu_options,
        default = isempty(items) ? nothing : initial_index,
        width = 286,
    )
    kind_label = Label(controls[3, 1:2], _model_kind(initial_model);
        fontsize = 13, color = _UI_BLUE, halign = :left)

    Label(controls[4, 1:2], "MODEL PARAMETERS";
        fontsize = 12, font = :bold, color = _UI_MUTED, halign = :left)
    field_labels = Label[]
    field_inputs = Textbox[]
    for i in 1:_MAX_MODEL_FIELDS
        label = Label(controls[4 + i, 1], ""; color = _UI_INK, halign = :left)
        input = Textbox(controls[4 + i, 2];
            width = 286, placeholder = "", fontsize = 12,
            reset_on_defocus = false,
            bordercolor = _UI_LINE, bordercolor_focused = _UI_BLUE,
        )
        push!(field_labels, label)
        push!(field_inputs, input)
    end
    colsize!(controls, 1, Fixed(112))
    colsize!(controls, 2, Fixed(286))
    rowgap!(controls, 8)

    action_row = 5 + _MAX_MODEL_FIELDS
    solve_actions = GridLayout(controls[action_row, 1:2])
    solve_button = Button(solve_actions[1, 1];
        label = "Solve", buttoncolor = _UI_BLUE, buttoncolor_hover = RGBf(0.06, 0.32, 0.57),
        labelcolor = :white, width = 278, height = 40)
    cancel_button = Button(solve_actions[1, 2];
        label = "Cancel", width = 112, height = 40, buttoncolor = _UI_DISABLED)
    colsize!(solve_actions, 1, Fixed(278))
    colsize!(solve_actions, 2, Fixed(112))
    colgap!(solve_actions, 8)

    path_input = Textbox(controls[action_row + 1, 1:2];
        width = 406, placeholder = "Project or CSV path",
        stored_string = joinpath(pwd(), "diffeq-workbench.json"),
        fontsize = 12, reset_on_defocus = false,
        bordercolor = _UI_LINE, bordercolor_focused = _UI_BLUE)
    open_browse_button = Button(controls[action_row + 2, 1];
        label = "Open...", width = 112, buttoncolor = _UI_PANEL)
    load_button = Button(controls[action_row + 2, 2];
        label = "Load Project", width = 286, buttoncolor = _UI_PANEL)
    save_browse_button = Button(controls[action_row + 3, 1];
        label = "Save As...", width = 112, buttoncolor = _UI_PANEL)
    save_button = Button(controls[action_row + 3, 2];
        label = "Save Project", width = 286, buttoncolor = _UI_PANEL)
    csv_browse_button = Button(controls[action_row + 4, 1];
        label = "CSV...", width = 112, buttoncolor = _UI_PANEL)
    export_button = Button(controls[action_row + 4, 2];
        label = "Export CSV", width = 286, buttoncolor = _UI_PANEL)

    line_axis = Axis(plots[1, 1];
        title = "Solution", xlabel = "Independent variable", ylabel = "State",
        backgroundcolor = _UI_PANEL,
        xgridcolor = RGBAf(0.2, 0.25, 0.3, 0.10),
        ygridcolor = RGBAf(0.2, 0.25, 0.3, 0.10),
    )
    detail_axis = Axis(plots[1, 2];
        title = "Phase portrait / contours", xlabel = "State 1", ylabel = "State 2",
        backgroundcolor = _UI_PANEL,
        xgridcolor = RGBAf(0.2, 0.25, 0.3, 0.10),
        ygridcolor = RGBAf(0.2, 0.25, 0.3, 0.10),
    )
    colgap!(plots, 18)

    status_text = Observable("Ready")
    status_color = Observable(_UI_GREEN)
    status = GridLayout(fig[3, 1:2])
    Label(status[1, 1], "STATUS"; fontsize = 11, font = :bold, color = _UI_MUTED, halign = :left)
    Label(status[1, 2], status_text; fontsize = 13, color = status_color, halign = :left,
        tellwidth = false)
    colsize!(status, 1, Fixed(64))

    model_ref = Ref(initial_model)
    solve_state = _AsyncSolveState()
    legend_ref = Ref{Any}(nothing)
    active_fields = Ref{Vector{Tuple{Symbol, String, Any}}}(Tuple{Symbol, String, Any}[])
    guarded_buttons = (
        save_button, load_button, export_button,
        open_browse_button, save_browse_button, csv_browse_button,
    )

    for input in field_inputs
        on(input.displayed_string) do _
            was_busy = _invalidate_solve!(solve_state; cancel_running = true)
            _reset_plots!(line_axis, detail_axis; legend_ref)
            was_busy && set_status("Model changed; cancelling the active solve..."; busy = true)
        end
    end

    function set_status(message; error = false, busy = false)
        status_text[] = message
        status_color[] = error ? RGBf(0.72, 0.16, 0.16) : busy ? _UI_BLUE : _UI_GREEN
    end

    function set_busy(busy)
        for button in guarded_buttons
            _set_button_enabled!(button, !busy)
        end
        _set_button_enabled!(solve_button, !busy;
            color = _UI_BLUE, hover = RGBf(0.06, 0.32, 0.57), labelcolor = :white)
        _set_button_enabled!(cancel_button, busy;
            color = _UI_ORANGE, hover = RGBf(0.78, 0.34, 0.08), labelcolor = :white)
        solve_button.label[] = busy ? "Solving..." : "Solve"
        return nothing
    end

    function require_idle()
        if _is_busy(solve_state)
            set_status("A solve is active; cancel it before another action"; busy = true)
            return false
        end
        return true
    end

    function show_model(model)
        fields = _editable_fields(model)
        length(fields) > _MAX_MODEL_FIELDS &&
            set_status("Showing the first $_MAX_MODEL_FIELDS editable fields"; error = true)
        fields = fields[1:min(end, _MAX_MODEL_FIELDS)]
        active = Tuple{Symbol, String, Any}[]
        for i in eachindex(field_inputs)
            visible = i <= length(fields)
            rowsize!(controls, 4 + i, Fixed(visible ? 30 : 0))
            field_labels[i].blockscene.visible[] = visible
            field_inputs[i].blockscene.visible[] = visible
            if visible
                name, value = fields[i]
                label = replace(titlecase(replace(string(name), '_' => ' ')), " " => "\n")
                field_labels[i].text[] = label
                text = _field_text(value)
                Makie.set!(field_inputs[i], text)
                push!(active, (name, text, value))
            else
                field_labels[i].text[] = ""
                Makie.set!(field_inputs[i], "")
            end
        end
        active_fields[] = active
        model_ref[] = model
        _invalidate_solve!(solve_state; cancel_running = true)
        _reset_plots!(line_axis, detail_axis; legend_ref)
        kind_label.text[] = _model_kind(model)
        nothing
    end

    function edited_model()
        editors = map(enumerate(active_fields[])) do (i, (name, _, old))
            (name, field_inputs[i].displayed_string[], old)
        end
        _rebuild_model(model_ref[], editors)
    end

    on(example_menu.selection) do index
        index === nothing && return
        was_busy = _is_busy(solve_state)
        model = last(items[index])
        show_model(model)
        if was_busy
            set_status("Loaded $(first(items[index])); cancelling the previous solve..."; busy = true)
        else
            set_status("Loaded $(first(items[index]))")
        end
    end

    on(solve_button.clicks) do _
        require_idle() || return
        _invalidate_solve!(solve_state)
        _reset_plots!(line_axis, detail_axis; legend_ref)
        try
            model = edited_model()
            message = _validation_message(validate_model(model))
            message === nothing || throw(ArgumentError(message))
            model_ref[] = model
            _start_background_solve!(
                solve_state,
                (cancelled, progress) -> solve_model(model; cancelled, progress);
                onbusy = () -> begin
                    set_busy(true)
                    set_status("Starting $(_model_kind(model)) solve..."; busy = true)
                end,
                onprogress = (fraction, progress_message) ->
                    set_status("$(round(Int, 100 * fraction))%  $progress_message"; busy = true),
                oncomplete = result -> begin
                    if _result_succeeded(result)
                        _plot_result!(line_axis, detail_axis, result; legend_ref)
                        set_status("Solve complete")
                    else
                        _clear_result!(solve_state)
                        _reset_plots!(line_axis, detail_axis; legend_ref)
                        set_status(_result_failure_message(result); error = true)
                    end
                end,
                oncancel = () -> begin
                    _reset_plots!(line_axis, detail_axis; legend_ref)
                    set_status("Solve cancelled")
                end,
                onerror = (error, _) -> begin
                    _reset_plots!(line_axis, detail_axis; legend_ref)
                    set_status("Solve failed: $(sprint(showerror, error))"; error = true)
                end,
                onstale = () -> begin
                    _reset_plots!(line_axis, detail_axis; legend_ref)
                    set_status("Solve discarded because the model changed")
                end,
                onfinish = () -> set_busy(false),
            )
        catch error
            _clear_result!(solve_state)
            _reset_plots!(line_axis, detail_axis; legend_ref)
            set_busy(false)
            set_status("Solve failed: $(sprint(showerror, error))"; error = true)
        end
    end

    on(cancel_button.clicks) do _
        if _request_cancel!(solve_state)
            _clear_result!(solve_state)
            set_status("Cancelling solve..."; busy = true)
        else
            set_status("No active solve")
        end
    end

    on(save_button.clicks) do _
        require_idle() || return
        try
            model = edited_model()
            path = _path_value(path_input)
            _save_project(model, path)
            model_ref[] = model
            set_status("Saved project to $path")
        catch error
            set_status("Save failed: $(sprint(showerror, error))"; error = true)
        end
    end

    on(load_button.clicks) do _
        require_idle() || return
        try
            path = _path_value(path_input)
            model = load_project(path)
            show_model(model)
            set_status("Loaded project from $path")
        catch error
            set_status("Load failed: $(sprint(showerror, error))"; error = true)
        end
    end

    on(export_button.clicks) do _
        require_idle() || return
        try
            result = _current_result(solve_state)
            result === nothing && throw(ArgumentError("solve a model before exporting"))
            path = _path_value(path_input)
            endswith(lowercase(path), ".csv") || (path = splitext(path)[1] * ".csv")
            _export_csv(result, path)
            set_status("Exported results to $path")
        catch error
            set_status("Export failed: $(sprint(showerror, error))"; error = true)
        end
    end

    function browse(kind)
        require_idle() || return
        try
            disposition, selected = _select_file(kind, _path_value(path_input))
            if disposition == :fallback
                Makie.focus!(path_input)
                set_status("No native dialog configured; edit the path directly")
            elseif disposition == :cancelled
                set_status("File selection cancelled")
            else
                Makie.set!(path_input, selected)
                set_status("Selected $selected")
            end
        catch error
            set_status("File selection failed: $(sprint(showerror, error))"; error = true)
        end
    end

    on(open_browse_button.clicks) do _
        browse(:open_project)
    end
    on(save_browse_button.clicks) do _
        browse(:save_project)
    end
    on(csv_browse_button.clicks) do _
        browse(:export_csv)
    end

    show_model(initial_model)
    set_busy(false)
    fig
end

"""
    launch_workbench(; initial_model=nothing)

Display the workbench with the currently active Makie backend and wait for the
native window to close when the backend returns a waitable screen.
"""
function launch_workbench(; initial_model = nothing)
    figure = build_workbench(; initial_model)
    screen = display(figure)
    try
        wait(screen)
    catch error
        error isa MethodError || rethrow()
    end
    figure
end
