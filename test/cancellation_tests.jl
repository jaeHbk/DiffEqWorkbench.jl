using DiffEqWorkbench
using Test

const DEW = DiffEqWorkbench

@testset "Cancellable backend execution" begin
    ode_model = DEW.ODEModel(
        name="Cancellable growth",
        states=["u"],
        rhs=["u"],
        initial=[1.0],
        tspan=(0.0, 100.0),
        solver=DEW.SolverOptions(
            algorithm="tsit5",
            save_points=200,
            maxiters=1_000_000,
        ),
    )

    @testset "ODE cancellation before integration" begin
        updates = Tuple{Float64,String}[]
        result = DEW.solve_model(
            ode_model;
            cancelled=() -> true,
            progress=(fraction, message) -> push!(updates, (fraction, message)),
        )

        @test !result.stats.success
        @test size(result.values) == (1, 1)
        @test result.times == [ode_model.tspan[1]]
        @test any(contains("cancel"), lowercase.(result.stats.diagnostics))
        @test last(updates) == (1.0, "Solve cancelled")
        @test issorted(first.(updates))
    end

    @testset "ODE cancellation during integration" begin
        checks = Ref(0)
        updates = Tuple{Float64,String}[]
        result = DEW.solve_model(
            DEW.SciMLODEBackend(),
            ode_model;
            cancelled=() -> begin
                checks[] += 1
                return checks[] >= 2
            end,
            progress=(fraction, message) -> push!(updates, (fraction, message)),
        )

        @test checks[] == 2
        @test !result.stats.success
        @test result.times[end] < ode_model.tspan[2]
        @test any(contains("cancelled during integration"), result.stats.diagnostics)
        @test last(updates) == (1.0, "Solve cancelled")
        @test issorted(first.(updates))
    end

    poisson_model = DEW.Poisson2DModel(
        name="Cancellable Poisson solve",
        cells=(4, 4),
        sample_points=(5, 5),
        source="2*pi^2*sin(pi*x)*sin(pi*y)",
        boundary="0",
    )

    @testset "Gridap cancellation before work" begin
        updates = Tuple{Float64,String}[]
        error = try
            DEW.solve_model(
                poisson_model;
                cancelled=() -> true,
                progress=(fraction, message) -> push!(updates, (fraction, message)),
            )
            nothing
        catch caught
            caught
        end

        @test error isa DEW.SolveCancelled
        @test occursin("before validation", sprint(showerror, error))
        @test issorted(first.(updates))
    end

    @testset "Gridap cancellation after direct solve" begin
        armed = Ref(false)
        checks_after_solve_started = Ref(0)
        updates = Tuple{Float64,String}[]
        progress = function (fraction, message)
            push!(updates, (fraction, message))
            fraction == 0.65 && (armed[] = true)
        end
        cancelled = function ()
            armed[] || return false
            checks_after_solve_started[] += 1
            return checks_after_solve_started[] >= 2
        end

        error = try
            DEW.solve_model(
                DEW.GridapPoissonBackend(),
                poisson_model;
                cancelled=cancelled,
                progress=progress,
            )
            nothing
        catch caught
            caught
        end

        @test error isa DEW.SolveCancelled
        @test occursin(
            "after the noninterruptible finite-element solve",
            sprint(showerror, error),
        )
        @test checks_after_solve_started[] == 2
        @test issorted(first.(updates))
        @test last(updates)[1] == 0.65
    end
end
