@testset "SciML ODE backend" begin
    model = ODEModel(
        name="Exponential decay",
        states=["u"],
        rhs=["-rate*u"],
        initial=[2.0],
        parameters=Dict("rate" => 0.5),
        tspan=(0.0, 4.0),
        solver=SolverOptions(algorithm="tsit5", save_points=101),
    )
    progress = Tuple{Float64,String}[]
    result = solve_model(model; progress=(fraction, message) -> push!(progress, (fraction, message)))

    @test result isa ODEResult
    @test result.stats.success
    @test size(result.values) == (1, 101)
    @test isapprox(result.values[1, end], 2exp(-2); rtol=2e-5)
    @test first(progress)[1] == 0.05
    @test last(progress)[1] == 1.0

    stiff = ODEModel(
        name="Simple stiff decay",
        states=["u"],
        rhs=["-1000*u"],
        initial=[1.0],
        tspan=(0.0, 0.1),
        solver=SolverOptions(algorithm="auto", save_points=20),
    )
    @test solve_model(stiff).stats.success

    interrupted = ODEModel(
        name="Iteration-limited growth",
        states=["u"],
        rhs=["u"],
        initial=[1.0],
        tspan=(0.0, 100.0),
        solver=SolverOptions(algorithm="tsit5", save_points=10, maxiters=1),
    )
    partial = solve_model(interrupted)
    @test !partial.stats.success
    @test !DiffEqWorkbench._result_succeeded(partial)
end
