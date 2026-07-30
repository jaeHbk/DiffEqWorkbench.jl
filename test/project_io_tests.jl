@testset "Project persistence and CSV export" begin
    mktempdir() do directory
        ode = example_model("Lotka-Volterra")
        project_path = joinpath(directory, "predator-prey.dew.json")
        @test save_project(project_path, ode) == project_path
        loaded = load_project(project_path)
        @test loaded isa ODEModel
        @test loaded.name == ode.name
        @test loaded.parameters == ode.parameters
        @test loaded.solver.save_points == ode.solver.save_points

        result = solve_model(ODEModel(
            name="CSV",
            states=["u"],
            rhs=["-u"],
            initial=[1.0],
            tspan=(0.0, 1.0),
            solver=SolverOptions(save_points=4),
        ))
        csv_path = joinpath(directory, "result.csv")
        export_result_csv(csv_path, result)
        lines = readlines(csv_path)
        @test lines[1] == "t,u"
        @test length(lines) == 5

        field = FieldResult(
            "field",
            [0.0, 1.0, 2.0],
            [10.0, 20.0],
            [1.0 2.0; 3.0 4.0; 5.0 6.0],
            RunStats("test", "none", 0.0, 0, true, String[]),
        )
        field_path = joinpath(directory, "field.csv")
        export_result_csv(field_path, field)
        @test readlines(field_path) == [
            "x,y,value",
            "0,10,1",
            "1,10,3",
            "2,10,5",
            "0,20,2",
            "1,20,4",
            "2,20,6",
        ]

        protected_path = joinpath(directory, "protected.csv")
        write(protected_path, "existing data\n")
        failed_stats = RunStats("test", "none", 0.0, 0, false, ["failed"])
        failed_result = ODEResult(
            "failed",
            ["u"],
            [0.0],
            reshape([1.0], 1, 1),
            failed_stats,
        )
        @test_throws ArgumentError export_result_csv(protected_path, failed_result)
        @test read(protected_path, String) == "existing data\n"

        mismatched_result = ODEResult(
            "mismatched",
            ["u"],
            [0.0, 1.0],
            reshape([1.0], 1, 1),
            result.stats,
        )
        @test_throws ArgumentError export_result_csv(protected_path, mismatched_result)
        @test read(protected_path, String) == "existing data\n"

        nonfinite_field = FieldResult(
            "nonfinite",
            [0.0],
            [0.0],
            reshape([Inf], 1, 1),
            field.stats,
        )
        @test_throws ArgumentError export_result_csv(protected_path, nonfinite_field)
        @test read(protected_path, String) == "existing data\n"

        @test export_result_csv(protected_path, result) == abspath(protected_path)
        @test first(readlines(protected_path)) == "t,u"

        malformed_path = joinpath(directory, "malformed.json")
        write(
            malformed_path,
            """
            {
              "schema_version": 1,
              "kind": "ode_ivp",
              "name": "Malformed",
              "states": ["u"],
              "rhs": ["-u"],
              "initial": [true],
              "parameters": {},
              "tspan": [0, 1],
              "solver": {"save_points": true}
            }
            """,
        )
        @test_throws ArgumentError load_project(malformed_path)
    end
end
