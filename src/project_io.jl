const PROJECT_FILE_BYTE_LIMIT = 2_097_152
const PROJECT_COLLECTION_ITEM_LIMIT = 256

const ODE_PROJECT_KEYS = Set([
    "schema_version",
    "kind",
    "name",
    "states",
    "rhs",
    "initial",
    "parameters",
    "tspan",
    "solver",
])
const POISSON_PROJECT_KEYS = Set([
    "schema_version",
    "kind",
    "name",
    "xspan",
    "yspan",
    "cells",
    "source",
    "boundary",
    "order",
    "sample_points",
])
const SOLVER_PROJECT_KEYS = Set([
    "algorithm",
    "abstol",
    "reltol",
    "save_points",
    "maxiters",
])

function _solver_to_dict(options::SolverOptions)
    return Dict(
        "algorithm" => options.algorithm,
        "abstol" => options.abstol,
        "reltol" => options.reltol,
        "save_points" => options.save_points,
        "maxiters" => options.maxiters,
    )
end

function _model_to_dict(model::ODEModel)
    return Dict(
        "schema_version" => model.schema_version,
        "kind" => "ode_ivp",
        "name" => model.name,
        "states" => model.states,
        "rhs" => model.rhs,
        "initial" => model.initial,
        "parameters" => model.parameters,
        "tspan" => collect(model.tspan),
        "solver" => _solver_to_dict(model.solver),
    )
end

function _model_to_dict(model::Poisson2DModel)
    return Dict(
        "schema_version" => model.schema_version,
        "kind" => "poisson_2d",
        "name" => model.name,
        "xspan" => collect(model.xspan),
        "yspan" => collect(model.yspan),
        "cells" => collect(model.cells),
        "source" => model.source,
        "boundary" => model.boundary,
        "order" => model.order,
        "sample_points" => collect(model.sample_points),
    )
end

function _required(object, key::String)
    haskey(object, key) || throw(ArgumentError("Project is missing required field \"$key\""))
    return object[key]
end

function _as_object(value, field::String)
    value isa AbstractDict || throw(ArgumentError("\"$field\" must be a JSON object"))
    return value
end

function _as_array(value, field::String; max_items::Union{Nothing,Int}=nothing)
    value isa AbstractVector || throw(ArgumentError("\"$field\" must be a JSON array"))
    if !isnothing(max_items) && length(value) > max_items
        throw(ArgumentError(
            "\"$field\" contains $(length(value)) items; the limit is $max_items",
        ))
    end
    return value
end

function _as_string(value, field::String)
    value isa AbstractString || throw(ArgumentError("\"$field\" must be a string"))
    return String(value)
end

function _reject_unknown_keys(object, allowed::Set{String}, field::String)
    unknown = sort!(
        String[String(key) for key in keys(object) if !(String(key) in allowed)],
    )
    isempty(unknown) && return nothing
    noun = length(unknown) == 1 ? "field" : "fields"
    throw(ArgumentError(
        "\"$field\" contains unknown $noun: $(join(repr.(unknown), ", "))",
    ))
end

function _as_float(value, field::String)
    value isa Real && !(value isa Bool) ||
        throw(ArgumentError("\"$field\" must be a number"))
    result = try
        Float64(value)
    catch error
        error isa InexactError || error isa OverflowError || rethrow()
        throw(ArgumentError("\"$field\" must be representable as a number"))
    end
    isfinite(result) || throw(ArgumentError("\"$field\" must be finite"))
    return result
end

function _as_int(value, field::String)
    value isa Integer && !(value isa Bool) ||
        throw(ArgumentError("\"$field\" must be an integer"))
    return try
        Int(value)
    catch error
        error isa InexactError || error isa OverflowError || rethrow()
        throw(ArgumentError("\"$field\" must be representable as an integer"))
    end
end

function _float_pair(value, field::String)
    value = _as_array(value, field)
    length(value) == 2 || throw(ArgumentError("\"$field\" must contain two values"))
    return (
        _as_float(value[1], "$field[1]"),
        _as_float(value[2], "$field[2]"),
    )
end

function _int_pair(value, field::String)
    value = _as_array(value, field)
    length(value) == 2 || throw(ArgumentError("\"$field\" must contain two values"))
    return (
        _as_int(value[1], "$field[1]"),
        _as_int(value[2], "$field[2]"),
    )
end

function _solver_from_object(object)
    object = _as_object(object, "solver")
    _reject_unknown_keys(object, SOLVER_PROJECT_KEYS, "solver")
    return SolverOptions(
        algorithm=_as_string(get(object, "algorithm", "auto"), "solver.algorithm"),
        abstol=_as_float(get(object, "abstol", 1.0e-8), "solver.abstol"),
        reltol=_as_float(get(object, "reltol", 1.0e-6), "solver.reltol"),
        save_points=_as_int(get(object, "save_points", 500), "solver.save_points"),
        maxiters=_as_int(get(object, "maxiters", 1_000_000), "solver.maxiters"),
    )
end

function _model_from_object(object)
    object = _as_object(object, "project")
    schema_version = _as_int(_required(object, "schema_version"), "schema_version")
    kind = _as_string(_required(object, "kind"), "kind")
    if kind == "ode_ivp"
        _reject_unknown_keys(object, ODE_PROJECT_KEYS, "project")
        states_object = _as_array(
            _required(object, "states"),
            "states";
            max_items=MAX_ODE_STATES,
        )
        rhs_object = _as_array(
            _required(object, "rhs"),
            "rhs";
            max_items=MAX_ODE_STATES,
        )
        initial_object = _as_array(
            _required(object, "initial"),
            "initial";
            max_items=MAX_ODE_STATES,
        )
        parameters_object = _as_object(get(object, "parameters", Dict()), "parameters")
        length(parameters_object) <= PROJECT_COLLECTION_ITEM_LIMIT ||
            throw(ArgumentError(
                "\"parameters\" contains $(length(parameters_object)) items; " *
                "the limit is $PROJECT_COLLECTION_ITEM_LIMIT",
            ))
        parameters = Dict{String,Float64}(
            String(key) => _as_float(value, "parameters.$key")
            for (key, value) in pairs(parameters_object)
        )
        solver_object = get(object, "solver", Dict())
        return ODEModel(
            schema_version=schema_version,
            name=_as_string(_required(object, "name"), "name"),
            states=[
                _as_string(value, "states[$index]")
                for (index, value) in pairs(states_object)
            ],
            rhs=[
                _as_string(value, "rhs[$index]")
                for (index, value) in pairs(rhs_object)
            ],
            initial=[
                _as_float(value, "initial[$index]")
                for (index, value) in pairs(initial_object)
            ],
            parameters=parameters,
            tspan=_float_pair(_required(object, "tspan"), "tspan"),
            solver=_solver_from_object(solver_object),
        )
    elseif kind == "poisson_2d"
        _reject_unknown_keys(object, POISSON_PROJECT_KEYS, "project")
        return Poisson2DModel(
            schema_version=schema_version,
            name=_as_string(_required(object, "name"), "name"),
            xspan=_float_pair(_required(object, "xspan"), "xspan"),
            yspan=_float_pair(_required(object, "yspan"), "yspan"),
            cells=_int_pair(_required(object, "cells"), "cells"),
            source=_as_string(_required(object, "source"), "source"),
            boundary=_as_string(_required(object, "boundary"), "boundary"),
            order=_as_int(get(object, "order", 1), "order"),
            sample_points=_int_pair(get(object, "sample_points", [51, 51]), "sample_points"),
        )
    end
    throw(ArgumentError("Unsupported project kind \"$kind\""))
end

"""
    save_project(path, model)

Atomically write a validated model to the versioned JSON project format.
"""
function save_project(path::AbstractString, model::AbstractModel)
    assert_valid(model)
    destination = abspath(expanduser(String(path)))
    mkpath(dirname(destination))
    temporary, stream = mktemp(dirname(destination))
    try
        JSON3.pretty(stream, _model_to_dict(model))
        write(stream, '\n')
        byte_count = position(stream)
        byte_count <= PROJECT_FILE_BYTE_LIMIT ||
            throw(ArgumentError(
                "Serialized project is $byte_count bytes; the limit is " *
                "$PROJECT_FILE_BYTE_LIMIT bytes",
            ))
        close(stream)
        Base.Filesystem.rename(temporary, destination)
    catch
        isopen(stream) && close(stream)
        isfile(temporary) && rm(temporary)
        rethrow()
    end
    return destination
end

"""
    load_project(path)

Load and validate an ODE or Poisson project from JSON.
"""
function load_project(path::AbstractString)
    source = abspath(expanduser(String(path)))
    contents = open(source, "r") do stream
        byte_count = filesize(stream)
        byte_count <= PROJECT_FILE_BYTE_LIMIT ||
            throw(ArgumentError(
                "Project file is $byte_count bytes; the limit is " *
                "$PROJECT_FILE_BYTE_LIMIT bytes",
            ))
        bytes = read(stream, PROJECT_FILE_BYTE_LIMIT + 1)
        length(bytes) <= PROJECT_FILE_BYTE_LIMIT && eof(stream) ||
            throw(ArgumentError(
                "Project file exceeds the $PROJECT_FILE_BYTE_LIMIT-byte limit",
            ))
        return String(bytes)
    end
    object = try
        JSON3.read(contents)
    catch error
        throw(ArgumentError(
            "Project file is not valid JSON: $(sprint(showerror, error))",
        ))
    end
    model = _model_from_object(object)
    assert_valid(model)
    return model
end

function _csv_cell(value::AbstractString)
    escaped = replace(value, '"' => "\"\"")
    return occursin(r"[\",\n\r]", escaped) ? "\"$escaped\"" : escaped
end

function _validate_export(result::ODEResult)
    result.stats.success ||
        throw(ArgumentError("cannot export an unsuccessful ODE solve"))
    size(result.values) == (length(result.states), length(result.times)) ||
        throw(ArgumentError("ODE result dimensions do not match its states and times"))
    all(isfinite, result.times) ||
        throw(ArgumentError("ODE result times must be finite"))
    all(isfinite, result.values) ||
        throw(ArgumentError("ODE result values must be finite"))
    return nothing
end

function _validate_export(result::FieldResult)
    result.stats.success ||
        throw(ArgumentError("cannot export an unsuccessful field solve"))
    size(result.values) == (length(result.x), length(result.y)) ||
        throw(ArgumentError("field result dimensions do not match its coordinates"))
    all(isfinite, result.x) && all(isfinite, result.y) ||
        throw(ArgumentError("field result coordinates must be finite"))
    all(isfinite, result.values) ||
        throw(ArgumentError("field result values must be finite"))
    return nothing
end

function _write_atomically(writer, destination::AbstractString)
    mkpath(dirname(destination))
    temporary, stream = mktemp(dirname(destination))
    try
        writer(stream)
        close(stream)
        Base.Filesystem.rename(temporary, destination)
    catch
        isopen(stream) && close(stream)
        isfile(temporary) && rm(temporary)
        rethrow()
    end
    return destination
end

function export_result_csv(path::AbstractString, result::ODEResult)
    _validate_export(result)
    destination = abspath(expanduser(String(path)))
    return _write_atomically(destination) do stream
        println(stream, join(["t"; _csv_cell.(result.states)], ","))
        for column in axes(result.values, 2)
            @printf(stream, "%.17g", result.times[column])
            for row in axes(result.values, 1)
                @printf(stream, ",%.17g", result.values[row, column])
            end
            println(stream)
        end
    end
end

function export_result_csv(path::AbstractString, result::FieldResult)
    _validate_export(result)
    destination = abspath(expanduser(String(path)))
    return _write_atomically(destination) do stream
        println(stream, "x,y,value")
        for row in eachindex(result.y), column in eachindex(result.x)
            @printf(
                stream,
                "%.17g,%.17g,%.17g\n",
                result.x[column],
                result.y[row],
                result.values[column, row],
            )
        end
    end
end
