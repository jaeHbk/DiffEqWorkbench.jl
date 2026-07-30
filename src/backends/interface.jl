capabilities(::SciMLODEBackend) = (
    problem_types = ["ode_ivp"],
    algorithms = ["auto", "tsit5", "rosenbrock23"],
    events = false,
)

capabilities(::GridapPoissonBackend) = (
    problem_types = ["poisson_2d"],
    element_orders = 1:3,
    boundary_conditions = ["dirichlet"],
)

backend_for(::ODEModel) = SciMLODEBackend()
backend_for(::Poisson2DModel) = GridapPoissonBackend()

function _report_progress(progress, fraction::Real, message::AbstractString)
    progress === nothing || progress(clamp(Float64(fraction), 0.0, 1.0), String(message))
    return nothing
end

function solve_model(model::AbstractModel; progress=nothing)
    assert_valid(model)
    return solve_model(backend_for(model), model; progress)
end
