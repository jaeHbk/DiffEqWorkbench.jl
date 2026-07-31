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

    @testset "coupled harmonic oscillator accuracy" begin
        oscillator = ODEModel(
            name="Harmonic oscillator",
            states=["position", "velocity"],
            rhs=["velocity", "-frequency^2*position"],
            initial=[1.0, 0.0],
            parameters=Dict("frequency" => 2.0),
            tspan=(0.0, 2pi),
            solver=SolverOptions(
                algorithm="tsit5",
                abstol=1.0e-10,
                reltol=1.0e-9,
                save_points=129,
            ),
        )
        oscillator_result = solve_model(oscillator)
        expected_position = cos.(2 .* oscillator_result.times)
        expected_velocity = -2 .* sin.(2 .* oscillator_result.times)

        @test oscillator_result.stats.success
        @test size(oscillator_result.values) == (2, 129)
        @test maximum(abs, oscillator_result.values[1, :] .- expected_position) < 2.0e-7
        @test maximum(abs, oscillator_result.values[2, :] .- expected_velocity) < 4.0e-7
    end

    @testset "explicit time dependence" begin
        nonautonomous = ODEModel(
            name="Time-dependent forcing",
            states=["u"],
            rhs=["2*t - u"],
            initial=[1.0],
            tspan=(0.0, 4.0),
            solver=SolverOptions(
                algorithm="tsit5",
                abstol=1.0e-10,
                reltol=1.0e-9,
                save_points=81,
            ),
        )
        nonautonomous_result = solve_model(nonautonomous)
        expected = 2 .* nonautonomous_result.times .- 2 .+ 3exp.(-nonautonomous_result.times)

        @test nonautonomous_result.stats.success
        @test maximum(abs, nonautonomous_result.values[1, :] .- expected) < 2.0e-7
    end

    @testset "direct Rosenbrock23 stiff accuracy" begin
        rosenbrock = ODEModel(
            name="Stiff manufactured solution",
            states=["u"],
            rhs=["-rate*(u - cos(t)) - sin(t)"],
            initial=[1.0],
            parameters=Dict("rate" => 1000.0),
            tspan=(0.0, 2.0),
            solver=SolverOptions(
                algorithm="rosenbrock23",
                abstol=1.0e-9,
                reltol=1.0e-8,
                save_points=81,
            ),
        )
        rosenbrock_result = solve_model(rosenbrock)

        @test rosenbrock_result.stats.success
        @test rosenbrock_result.stats.algorithm == "Rosenbrock23"
        @test maximum(
            abs,
            rosenbrock_result.values[1, :] .- cos.(rosenbrock_result.times),
        ) < 2.0e-6
    end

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
