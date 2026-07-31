struct ValidationIssue
    level::Symbol
    field::String
    message::String
end

function Base.show(io::IO, issue::ValidationIssue)
    print(io, uppercase(String(issue.level)), " [", issue.field, "]: ", issue.message)
end

struct ModelValidationError <: Exception
    issues::Vector{ValidationIssue}
end

function Base.showerror(io::IO, error::ModelValidationError)
    errors = filter(issue -> issue.level == :error, error.issues)
    print(io, "Model validation failed")
    for issue in errors
        print(io, "\n  - ")
        show(io, issue)
    end
end

const VALID_ALGORITHMS = Set(["auto", "tsit5", "rosenbrock23"])
const IDENTIFIER_PATTERN = r"^[A-Za-z_][A-Za-z0-9_]*$"
const RESERVED_SYMBOLS = union(Set(["t", "pi", "e"]), UNARY_FUNCTIONS, BINARY_FUNCTIONS)
const MAX_MODEL_NAME_LENGTH = 256
const MAX_ODE_STATES = 64
const MAX_ODE_PARAMETERS = 256
const MAX_ODE_OUTPUT_VALUES = 5_000_000
const MAX_SOLVER_ITERATIONS = 10_000_000
const MAX_PDE_DEGREES_OF_FREEDOM = 500_000
const MAX_PDE_OUTPUT_VALUES = 1_000_000

function _validate_schema!(issues, model)
    model.schema_version == SCHEMA_VERSION ||
        push!(issues, ValidationIssue(
            :error,
            "schema_version",
            "Expected schema version $SCHEMA_VERSION, got $(model.schema_version)",
        ))
end

function _validate_interval!(issues, field, interval)
    all(isfinite, interval) ||
        push!(issues, ValidationIssue(:error, field, "Bounds must be finite"))
    interval[1] < interval[2] ||
        push!(issues, ValidationIssue(:error, field, "Lower bound must be less than upper bound"))
end

function _valid_identifier(name::String)
    return occursin(IDENTIFIER_PATTERN, name) && !(name in RESERVED_SYMBOLS)
end

function validate_model(model::ODEModel)
    issues = ValidationIssue[]
    _validate_schema!(issues, model)
    isempty(strip(model.name)) &&
        push!(issues, ValidationIssue(:warning, "name", "Model name is empty"))
    length(model.name) <= MAX_MODEL_NAME_LENGTH ||
        push!(issues, ValidationIssue(
            :error,
            "name",
            "Model name cannot exceed $MAX_MODEL_NAME_LENGTH characters",
        ))

    isempty(model.states) &&
        push!(issues, ValidationIssue(:error, "states", "At least one state is required"))
    length(model.states) <= MAX_ODE_STATES ||
        push!(issues, ValidationIssue(
            :error,
            "states",
            "At most $MAX_ODE_STATES states are supported",
        ))
    length(model.parameters) <= MAX_ODE_PARAMETERS ||
        push!(issues, ValidationIssue(
            :error,
            "parameters",
            "At most $MAX_ODE_PARAMETERS parameters are supported",
        ))
    length(model.states) == length(model.rhs) ||
        push!(issues, ValidationIssue(:error, "rhs", "Provide one right-hand side per state"))
    length(model.states) == length(model.initial) ||
        push!(issues, ValidationIssue(:error, "initial", "Provide one initial value per state"))
    length(unique(model.states)) == length(model.states) ||
        push!(issues, ValidationIssue(:error, "states", "State names must be unique"))

    for (index, state) in pairs(model.states)
        _valid_identifier(state) ||
            push!(issues, ValidationIssue(
                :error,
                "states[$index]",
                "\"$state\" is not an available identifier",
            ))
    end

    for (name, value) in model.parameters
        _valid_identifier(name) ||
            push!(issues, ValidationIssue(
                :error,
                "parameters.$name",
                "\"$name\" is not an available parameter identifier",
            ))
        name in model.states &&
            push!(issues, ValidationIssue(
                :error,
                "parameters.$name",
                "Parameter names cannot duplicate state names",
            ))
        isfinite(value) ||
            push!(issues, ValidationIssue(:error, "parameters.$name", "Value must be finite"))
    end

    _validate_interval!(issues, "tspan", model.tspan)
    for (index, value) in pairs(model.initial)
        isfinite(value) ||
            push!(issues, ValidationIssue(:error, "initial[$index]", "Value must be finite"))
    end

    options = model.solver
    lowercase(options.algorithm) in VALID_ALGORITHMS ||
        push!(issues, ValidationIssue(
            :error,
            "solver.algorithm",
            "Choose auto, tsit5, or rosenbrock23",
        ))
    isfinite(options.abstol) && options.abstol > 0 ||
        push!(issues, ValidationIssue(:error, "solver.abstol", "Tolerance must be positive"))
    isfinite(options.reltol) && options.reltol > 0 ||
        push!(issues, ValidationIssue(:error, "solver.reltol", "Tolerance must be positive"))
    2 <= options.save_points <= 100_000 ||
        push!(issues, ValidationIssue(
            :error,
            "solver.save_points",
            "Save points must be between 2 and 100000",
        ))
    1 <= options.maxiters <= MAX_SOLVER_ITERATIONS ||
        push!(issues, ValidationIssue(
            :error,
            "solver.maxiters",
            "Maximum iterations must be between 1 and $MAX_SOLVER_ITERATIONS",
        ))
    length(model.states) * options.save_points <= MAX_ODE_OUTPUT_VALUES ||
        push!(issues, ValidationIssue(
            :error,
            "solver.save_points",
            "Requested output exceeds the $MAX_ODE_OUTPUT_VALUES-value desktop limit",
        ))

    allowed_symbols = union(Set(model.states), Set(keys(model.parameters)), Set(["t"]))
    for (index, expression) in pairs(model.rhs)
        try
            compile_expression(expression, allowed_symbols)
        catch error
            if error isa ExpressionError
                push!(issues, ValidationIssue(:error, "rhs[$index]", sprint(showerror, error)))
            else
                rethrow()
            end
        end
    end
    return issues
end

function validate_model(model::Poisson2DModel)
    issues = ValidationIssue[]
    _validate_schema!(issues, model)
    isempty(strip(model.name)) &&
        push!(issues, ValidationIssue(:warning, "name", "Model name is empty"))
    length(model.name) <= MAX_MODEL_NAME_LENGTH ||
        push!(issues, ValidationIssue(
            :error,
            "name",
            "Model name cannot exceed $MAX_MODEL_NAME_LENGTH characters",
        ))
    _validate_interval!(issues, "xspan", model.xspan)
    _validate_interval!(issues, "yspan", model.yspan)

    for (index, count) in pairs(model.cells)
        2 <= count <= 512 ||
            push!(issues, ValidationIssue(
                :error,
                "cells[$index]",
                "Cell count must be between 2 and 512",
            ))
    end
    1 <= model.order <= 3 ||
        push!(issues, ValidationIssue(:error, "order", "Element order must be between 1 and 3"))
    estimated_dofs = (big(model.cells[1]) * model.order + 1) *
                     (big(model.cells[2]) * model.order + 1)
    estimated_dofs <= MAX_PDE_DEGREES_OF_FREEDOM ||
        push!(issues, ValidationIssue(
            :error,
            "cells",
            "Estimated finite-element system exceeds the " *
            "$MAX_PDE_DEGREES_OF_FREEDOM-degree-of-freedom desktop limit",
        ))
    for (index, count) in pairs(model.sample_points)
        2 <= count <= 1_000 ||
            push!(issues, ValidationIssue(
                :error,
                "sample_points[$index]",
                "Sample count must be between 2 and 1000",
            ))
    end
    prod(big.(model.sample_points)) <= MAX_PDE_OUTPUT_VALUES ||
        push!(issues, ValidationIssue(
            :error,
            "sample_points",
            "Requested field output exceeds the $MAX_PDE_OUTPUT_VALUES-value desktop limit",
        ))

    for (field, expression) in (("source", model.source), ("boundary", model.boundary))
        try
            compile_expression(expression, ("x", "y"))
        catch error
            if error isa ExpressionError
                push!(issues, ValidationIssue(:error, field, sprint(showerror, error)))
            else
                rethrow()
            end
        end
    end
    return issues
end

isvalid(model::AbstractModel) = !any(issue -> issue.level == :error, validate_model(model))

function assert_valid(model::AbstractModel)
    issues = validate_model(model)
    any(issue -> issue.level == :error, issues) && throw(ModelValidationError(issues))
    return model
end
