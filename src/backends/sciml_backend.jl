function _ode_algorithm(name::String)
    normalized = lowercase(name)
    normalized == "auto" && return AutoTsit5(Rosenbrock23())
    normalized == "tsit5" && return Tsit5()
    normalized == "rosenbrock23" && return Rosenbrock23()
    throw(ArgumentError("Unsupported ODE algorithm \"$name\""))
end

function _statistic(stats, name::Symbol, default::Int=0)
    hasproperty(stats, name) || return default
    value = getproperty(stats, name)
    return value isa Integer ? Int(value) : default
end

function _cancelled_ode_result(
    model::ODEModel,
    algorithm,
    started::UInt64,
    progress,
    stage::AbstractString,
)
    elapsed = (time_ns() - started) / 1.0e9
    diagnostics = ["Solve cancelled $stage"]
    stats = RunStats(
        "SciML/OrdinaryDiffEq",
        string(nameof(typeof(algorithm))),
        elapsed,
        0,
        false,
        diagnostics,
    )
    _report_progress(progress, 1.0, "Solve cancelled")
    return ODEResult(
        model.name,
        copy(model.states),
        [Float64(model.tspan[1])],
        reshape(copy(model.initial), :, 1),
        stats,
    )
end

function solve_model(
    ::SciMLODEBackend,
    model::ODEModel;
    progress=nothing,
    cancelled::Function=() -> false,
)
    assert_valid(model)
    started = time_ns()
    _report_progress(progress, 0.05, "Compiling equations")
    algorithm = _ode_algorithm(model.solver.algorithm)
    cancelled() &&
        return _cancelled_ode_result(
            model,
            algorithm,
            started,
            progress,
            "before integration started",
        )

    symbols = union(Set(model.states), Set(keys(model.parameters)), Set(["t"]))
    expressions = [compile_expression(expression, symbols) for expression in model.rhs]
    state_indices = Dict(name => index for (index, name) in pairs(model.states))
    parameters = copy(model.parameters)

    function derivative!(du, u, _, t)
        lookup = function (name::String)
            name == "t" && return t
            index = get(state_indices, name, 0)
            index > 0 && return u[index]
            return parameters[name]
        end
        @inbounds for index in eachindex(expressions)
            du[index] = evaluate_expression(expressions[index], lookup)
        end
        return nothing
    end

    _report_progress(progress, 0.15, "Solving $(length(model.states))-state system")
    problem = ODEProblem(derivative!, copy(model.initial), model.tspan)
    save_times = range(model.tspan[1], model.tspan[2]; length=model.solver.save_points)
    cancellation_observed = Ref(false)
    cancellation_callback = DiscreteCallback(
        (_, _, _) -> cancelled(),
        integrator -> begin
            cancellation_observed[] = true
            terminate!(integrator)
        end;
        save_positions=(true, false),
    )
    solution = OrdinaryDiffEq.solve(
        problem,
        algorithm;
        abstol=model.solver.abstol,
        reltol=model.solver.reltol,
        saveat=save_times,
        maxiters=model.solver.maxiters,
        callback=cancellation_callback,
    )

    successful = !cancellation_observed[] && SciMLBase.successful_retcode(solution)
    accepted = _statistic(solution.stats, :naccept, max(length(solution.t) - 1, 0))
    rejected = _statistic(solution.stats, :nreject)
    evaluations = _statistic(solution.stats, :nf)
    diagnostics = String[]
    rejected > max(10, accepted ÷ 2) &&
        push!(diagnostics, "The solver rejected many steps; consider a stiff algorithm.")
    evaluations > 0 && push!(diagnostics, "$evaluations right-hand-side evaluations")
    if cancellation_observed[]
        push!(diagnostics, "Solve cancelled during integration")
    elseif !successful
        push!(diagnostics, "Solver stopped with return code $(solution.retcode)")
    end

    values = Matrix{Float64}(undef, length(model.states), length(solution.u))
    for index in eachindex(solution.u)
        values[:, index] = solution.u[index]
    end
    finite_solution = all(isfinite, solution.t) && all(isfinite, values)
    if !finite_solution
        successful = false
        push!(diagnostics, "The solver produced non-finite output")
    end
    elapsed = (time_ns() - started) / 1.0e9
    stats = RunStats(
        "SciML/OrdinaryDiffEq",
        string(nameof(typeof(algorithm))),
        elapsed,
        accepted,
        successful,
        diagnostics,
    )
    completion_message = if cancellation_observed[]
        "Solve cancelled"
    elseif successful
        "Solve complete"
    else
        "Solve stopped"
    end
    _report_progress(progress, 1.0, completion_message)
    return ODEResult(
        model.name,
        copy(model.states),
        Float64.(solution.t),
        values,
        stats,
    )
end
