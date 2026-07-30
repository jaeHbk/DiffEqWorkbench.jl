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
end
