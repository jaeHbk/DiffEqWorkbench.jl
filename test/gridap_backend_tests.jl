using Test
using DiffEqWorkbench

const DEW = DiffEqWorkbench

function poisson_sine_model(; cells=(16, 16), order=1, sample_points=(17, 17))
    return DEW.Poisson2DModel(
        name="Manufactured sine solution",
        xspan=(0.0, 1.0),
        yspan=(0.0, 1.0),
        cells=cells,
        source="2*pi^2*sin(pi*x)*sin(pi*y)",
        boundary="0.0",
        order=order,
        sample_points=sample_points,
    )
end

function maximum_sine_error(result)
    return maximum(
        abs(
            result.values[ix, iy] -
            sin(pi * x) * sin(pi * y),
        )
        for (ix, x) in enumerate(result.x),
            (iy, y) in enumerate(result.y)
    )
end

@testset "Gridap Poisson backend" begin
    @testset "manufactured sine solution" begin
        updates = Tuple{Float64,String}[]
        progress(fraction, message) = push!(updates, (fraction, message))

        result = DEW.solve_model(
            DEW.GridapPoissonBackend(),
            poisson_sine_model();
            progress=progress,
        )

        @test result.model_name == "Manufactured sine solution"
        @test size(result.values) == (17, 17)
        @test all(isfinite, result.values)
        @test maximum_sine_error(result) < 1.5e-2
        @test maximum(abs, result.values[[1, end], :]) < 1.0e-12
        @test maximum(abs, result.values[:, [1, end]]) < 1.0e-12
        @test result.stats isa DEW.RunStats

        @test first(updates)[1] == 0.02
        @test last(updates) == (1.0, "Poisson solve complete")
        @test issorted(first.(updates))
        @test any(contains("mesh"), last.(updates))
        @test any(contains("Solving"), last.(updates))
    end

    @testset "mesh refinement reduces error" begin
        coarse = DEW.solve_model(
            DEW.GridapPoissonBackend(),
            poisson_sine_model(cells=(8, 8), sample_points=(21, 21)),
        )
        fine = DEW.solve_model(
            DEW.GridapPoissonBackend(),
            poisson_sine_model(cells=(16, 16), sample_points=(21, 21)),
        )

        coarse_error = maximum_sine_error(coarse)
        fine_error = maximum_sine_error(fine)
        @test fine_error < coarse_error
        @test fine_error < 0.35 * coarse_error
    end

    @testset "higher-order elements improve a non-polynomial solution" begin
        results = [
            DEW.solve_model(
                poisson_sine_model(
                    cells=(4, 4),
                    order=order,
                    sample_points=(25, 25),
                ),
            )
            for order in 1:3
        ]
        errors = maximum_sine_error.(results)

        @test all(result -> result.stats.success, results)
        @test all(result -> size(result.values) == (25, 25), results)
        @test errors[2] < 0.2 * errors[1]
        @test errors[3] < 0.2 * errors[2]
        @test errors[3] < 5.0e-4
    end

    @testset "rectangular domain with nonzero boundary data" begin
        model = DEW.Poisson2DModel(
            name="Linear manufactured solution",
            xspan=(-1.0, 2.0),
            yspan=(0.0, 1.5),
            cells=(6, 4),
            source="0",
            boundary="x + 2*y",
            order=2,
            sample_points=(13, 9),
        )
        result = DEW.solve_model(model)

        @test result.stats.success
        @test size(result.values) == (13, 9)
        @test maximum(
            abs(
                result.values[ix, iy] -
                (x + 2y),
            )
            for (ix, x) in enumerate(result.x),
                (iy, y) in enumerate(result.y)
        ) < 1.0e-10
    end

    @testset "invalid discretization is rejected" begin
        invalid = poisson_sine_model(cells=(0, 8))
        @test_throws DEW.ModelValidationError DEW.solve_model(
            DEW.GridapPoissonBackend(),
            invalid,
        )
    end
end
