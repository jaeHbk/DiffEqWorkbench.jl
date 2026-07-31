@testset "Model validation" begin
    @test isvalid(example_model("Damped oscillator"))
    @test isvalid(example_model("Poisson sine solution"))

    bad_model = ODEModel(
        states=["t", "t"],
        rhs=["x", "missing"],
        initial=[NaN],
        tspan=(1.0, 0.0),
        solver=SolverOptions(algorithm="unknown", save_points=1),
    )
    issues = validate_model(bad_model)
    @test count(issue -> issue.level == :error, issues) >= 7
    @test !isvalid(bad_model)
    @test_throws ModelValidationError assert_valid(bad_model)

    bad_poisson = Poisson2DModel(cells=(1, 20), source="x + unknown")
    @test !isvalid(bad_poisson)

    oversized_ode = ODEModel(
        name=repeat("x", 257),
        states=["u$i" for i in 1:65],
        rhs=fill("0", 65),
        initial=zeros(65),
        parameters=Dict("p$i" => 1.0 for i in 1:257),
        solver=SolverOptions(save_points=100_000, maxiters=10_000_001),
    )
    oversized_ode_fields = Set(issue.field for issue in validate_model(oversized_ode))
    @test "name" in oversized_ode_fields
    @test "states" in oversized_ode_fields
    @test "parameters" in oversized_ode_fields
    @test "solver.maxiters" in oversized_ode_fields
    @test "solver.save_points" in oversized_ode_fields

    oversized_poisson = Poisson2DModel(
        cells=(512, 512),
        order=3,
        sample_points=(1000, 1000),
    )
    oversized_poisson_issues = validate_model(oversized_poisson)
    @test any(
        issue -> issue.level == :error && issue.field == "cells",
        oversized_poisson_issues,
    )
end
