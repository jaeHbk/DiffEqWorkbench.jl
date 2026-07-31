using Test
using CairoMakie
using Makie
using DiffEqWorkbench

CairoMakie.activate!()

@testset "native UI async controller" begin
    state = DiffEqWorkbench._AsyncSolveState()
    started = Channel{Nothing}(1)
    release = Channel{Nothing}(1)
    progress_updates = Tuple{Float64, String}[]
    completed = Any[]
    cancellations = Ref(0)
    busy_transitions = Bool[]

    monitor = DiffEqWorkbench._start_background_solve!(
        state,
        (cancelled, progress) -> begin
            put!(started, nothing)
            progress(0.25, "Assembling")
            take!(release)
            cancelled() || error("the cancellation predicate was not updated")
            return :partial
        end;
        onbusy = () -> push!(busy_transitions, true),
        onprogress = (fraction, message) -> push!(progress_updates, (fraction, message)),
        oncomplete = result -> push!(completed, result),
        oncancel = () -> (cancellations[] += 1),
        onfinish = () -> push!(busy_transitions, false),
    )
    @test monitor isa Task
    take!(started)
    @test DiffEqWorkbench._is_busy(state)
    @test DiffEqWorkbench._start_background_solve!(state, (_, _) -> :duplicate) === nothing
    @test DiffEqWorkbench._request_cancel!(state)
    put!(release, nothing)
    wait(monitor)

    @test !DiffEqWorkbench._is_busy(state)
    @test DiffEqWorkbench._current_result(state) === nothing
    @test cancellations[] == 1
    @test isempty(completed)
    @test busy_transitions == [true, false]
    @test progress_updates == [(0.25, "Assembling")]

    stale_state = DiffEqWorkbench._AsyncSolveState()
    stale_started = Channel{Nothing}(1)
    stale_release = Channel{Nothing}(1)
    stale_callbacks = Ref(0)
    stale_monitor = DiffEqWorkbench._start_background_solve!(
        stale_state,
        (_, _) -> begin
            put!(stale_started, nothing)
            take!(stale_release)
            :stale
        end;
        oncomplete = _ -> error("stale solve was published"),
        onstale = () -> (stale_callbacks[] += 1),
    )
    take!(stale_started)
    @test DiffEqWorkbench._invalidate_solve!(stale_state; cancel_running = true)
    put!(stale_release, nothing)
    wait(stale_monitor)
    @test stale_callbacks[] == 1
    @test DiffEqWorkbench._current_result(stale_state) === nothing

    completed_state = DiffEqWorkbench._AsyncSolveState()
    completed_results = Any[]
    completed_monitor = DiffEqWorkbench._start_background_solve!(
        completed_state,
        (_, progress) -> begin
            progress(1.5, "Done")
            42
        end;
        oncomplete = result -> push!(completed_results, result),
    )
    wait(completed_monitor)
    @test completed_results == [42]
    @test DiffEqWorkbench._current_result(completed_state) == 42

    busy_failure_state = DiffEqWorkbench._AsyncSolveState()
    @test_throws ErrorException DiffEqWorkbench._start_background_solve!(
        busy_failure_state,
        (_, _) -> :unreachable;
        onbusy = () -> error("busy callback failed"),
    )
    @test !DiffEqWorkbench._is_busy(busy_failure_state)

    progress_failure_state = DiffEqWorkbench._AsyncSolveState()
    progress_errors = Exception[]
    progress_finishes = Ref(0)
    progress_failure_monitor = DiffEqWorkbench._start_background_solve!(
        progress_failure_state,
        (_, progress) -> begin
            progress(0.5, "Halfway")
            :discarded
        end;
        onprogress = (_, _) -> error("progress callback failed"),
        oncomplete = _ -> error("failed progress callback published a result"),
        onerror = (error, _) -> push!(progress_errors, error),
        onfinish = () -> (progress_finishes[] += 1),
    )
    wait(progress_failure_monitor)
    @test !DiffEqWorkbench._is_busy(progress_failure_state)
    @test DiffEqWorkbench._current_result(progress_failure_state) === nothing
    @test length(progress_errors) == 1
    @test occursin("progress callback failed", sprint(showerror, only(progress_errors)))
    @test progress_finishes[] == 1
end

@testset "native file dialog hooks" begin
    fallback = abspath("typed-project.json")
    DiffEqWorkbench.configure_file_dialog!()
    @test DiffEqWorkbench._select_file(:open_project, fallback) == (:fallback, fallback)

    seen = Ref("")
    DiffEqWorkbench.configure_file_dialog!(
        open_project = path -> begin
            seen[] = path
            "selected.json"
        end,
        save_project = () -> nothing,
        export_csv = _ -> "results.csv",
    )
    disposition, selected = DiffEqWorkbench._select_file(:open_project, fallback)
    @test disposition == :selected
    @test seen[] == fallback
    @test selected == abspath("selected.json")
    @test DiffEqWorkbench._select_file(:save_project, fallback) == (:cancelled, nothing)
    @test last(DiffEqWorkbench._select_file(:export_csv, fallback)) == abspath("results.csv")
    DiffEqWorkbench.configure_file_dialog!()
end

@testset "native workbench UI" begin
    first_model = DiffEqWorkbench.example_model("Damped oscillator")

    figure = DiffEqWorkbench.build_workbench(; initial_model = first_model)
    @test figure isa Makie.Figure
    @test Tuple(size(figure.scene)) == (1280, 820)
    @test DiffEqWorkbench._tokens("atan2(v, x), -x") == ["atan2(v, x)", "-x"]

    axes = filter(block -> block isa Makie.Axis, figure.content)
    @test length(axes) == 2
    figure_width, figure_height = size(figure.scene)
    for block in figure.content
        block.blockscene.visible[] || continue
        bounds = block.layoutobservables.computedbbox[]
        @test minimum(bounds)[1] >= 0
        @test minimum(bounds)[2] >= 0
        @test maximum(bounds)[1] <= figure_width
        @test maximum(bounds)[2] <= figure_height
    end
    button_labels = String[
        button.label[] for button in figure.content if button isa Makie.Button
    ]
    @test "Cancel" in button_labels
    @test all(label -> label in button_labels, ["Open...", "Save As...", "CSV..."])

    ode = DiffEqWorkbench.solve_model(DiffEqWorkbench.example_model("Damped oscillator"))
    legend_ref = Ref{Any}(nothing)
    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], ode; legend_ref)
    @test !isempty(axes[1].scene.plots)
    first_legend = legend_ref[]

    output = get(ENV, "DIFFEQWORKBENCH_UI_SNAPSHOT", tempname() * ".png")
    save(output, figure)
    @test isfile(output)
    @test filesize(output) > 0

    field = FieldResult(
        "smoke field",
        [0.0, 0.5, 1.0],
        [0.0, 1.0],
        [0.0 1.0; 1.0 2.0; 0.0 1.0],
        RunStats("smoke", "none", 0.0, 0, true, String[]),
    )
    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], field; legend_ref)
    @test legend_ref[] === nothing
    @test first_legend.parent === nothing
    @test !isempty(axes[2].scene.plots)
    @test axes[1].aspect[] isa Makie.DataAspect

    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], ode; legend_ref)
    @test axes[1].aspect[] === nothing
end
