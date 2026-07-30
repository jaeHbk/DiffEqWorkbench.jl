function examples()
    return Dict{String,AbstractModel}(
        "Damped oscillator" => ODEModel(
            name="Damped harmonic oscillator",
            states=["x", "v"],
            rhs=["v", "-2*zeta*omega*v - omega^2*x"],
            initial=[1.0, 0.0],
            parameters=Dict("zeta" => 0.08, "omega" => 2.0),
            tspan=(0.0, 15.0),
            solver=SolverOptions(save_points=600),
        ),
        "Logistic growth" => ODEModel(
            name="Logistic population growth",
            states=["population"],
            rhs=["rate*population*(1-population/capacity)"],
            initial=[5.0],
            parameters=Dict("rate" => 0.8, "capacity" => 100.0),
            tspan=(0.0, 12.0),
            solver=SolverOptions(save_points=400),
        ),
        "Lotka-Volterra" => ODEModel(
            name="Lotka-Volterra predator-prey system",
            states=["prey", "predator"],
            rhs=[
                "alpha*prey - beta*prey*predator",
                "delta*prey*predator - gamma*predator",
            ],
            initial=[10.0, 5.0],
            parameters=Dict(
                "alpha" => 1.1,
                "beta" => 0.4,
                "delta" => 0.1,
                "gamma" => 0.4,
            ),
            tspan=(0.0, 30.0),
            solver=SolverOptions(save_points=700),
        ),
        "Poisson sine solution" => Poisson2DModel(
            name="Poisson equation on the unit square",
            source="2*pi^2*sin(pi*x)*sin(pi*y)",
            boundary="0",
            cells=(24, 24),
            sample_points=(51, 51),
        ),
    )
end

function example_model(name::AbstractString)
    collection = examples()
    key = String(name)
    haskey(collection, key) || throw(KeyError(key))
    return collection[key]
end
