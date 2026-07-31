@testset "Project persistence and CSV export" begin
    mktempdir() do directory
        ode = example_model("Lotka-Volterra")
        project_path = joinpath(directory, "predator-prey.dew.json")
        @test save_project(project_path, ode) == project_path
        loaded = load_project(project_path)
        @test loaded isa ODEModel
        @test loaded.name == ode.name
        @test loaded.states == ode.states
        @test loaded.rhs == ode.rhs
        @test loaded.initial == ode.initial
        @test loaded.parameters == ode.parameters
        @test loaded.tspan == ode.tspan
        @test loaded.solver == ode.solver
        @test loaded.schema_version == ode.schema_version

        poisson = example_model("Poisson sine solution")
        poisson_path = joinpath(directory, "poisson.dew.json")
        save_project(poisson_path, poisson)
        loaded_poisson = load_project(poisson_path)
        @test loaded_poisson isa Poisson2DModel
        for field in fieldnames(Poisson2DModel)
            @test getfield(loaded_poisson, field) == getfield(poisson, field)
        end

        protected_project = joinpath(directory, "protected.dew.json")
        write(protected_project, "existing project\n")
        invalid_model = ODEModel(states=String[], rhs=String[], initial=Float64[])
        files_before_failed_save = sort(readdir(directory))
        @test_throws ModelValidationError save_project(protected_project, invalid_model)
        @test read(protected_project, String) == "existing project\n"
        @test sort(readdir(directory)) == files_before_failed_save

        @test save_project(protected_project, ode) == abspath(protected_project)
        @test load_project(protected_project).name == ode.name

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

@testset "Project format validation" begin
    mktempdir() do directory
        function load_text(text)
            path = joinpath(directory, "input.json")
            write(path, text)
            return load_project(path)
        end

        function format_error(text)
            error = try
                load_text(text)
                nothing
            catch caught
                caught
            end
            @test error isa ArgumentError
            return sprint(showerror, error)
        end

        minimal_ode = """
        {
          "schema_version": 1,
          "kind": "ode_ivp",
          "name": "Minimal",
          "states": ["u"],
          "rhs": ["-u"],
          "initial": [1],
          "tspan": [0, 1]
        }
        """
        loaded = load_text(minimal_ode)
        @test loaded.parameters == Dict{String,Float64}()
        @test loaded.solver == SolverOptions()

        @test occursin("not valid JSON", format_error("{"))
        @test occursin(
            "\"project\" must be a JSON object",
            format_error("[1, 2, 3]"),
        )
        @test occursin(
            "\"project\" must be a JSON object",
            format_error("42"),
        )
        @test occursin(
            "missing required field \"schema_version\"",
            format_error("{}"),
        )

        unknown_top = replace(
            minimal_ode,
            "\"name\": \"Minimal\"," => "\"name\": \"Minimal\", \"save_point\": 5,",
        )
        @test occursin(
            "\"project\" contains unknown field: \"save_point\"",
            format_error(unknown_top),
        )
        unknown_solver = replace(
            minimal_ode,
            "\"tspan\": [0, 1]" =>
                "\"tspan\": [0, 1], \"solver\": {\"save_point\": 5}",
        )
        @test occursin(
            "\"solver\" contains unknown field: \"save_point\"",
            format_error(unknown_solver),
        )

        shape_cases = [
            ("\"states\": [\"u\"]", "\"states\": {\"u\": 1}", "\"states\" must be a JSON array"),
            ("\"rhs\": [\"-u\"]", "\"rhs\": \"-u\"", "\"rhs\" must be a JSON array"),
            ("\"initial\": [1]", "\"initial\": 1", "\"initial\" must be a JSON array"),
            ("\"tspan\": [0, 1]", "\"tspan\": {}", "\"tspan\" must be a JSON array"),
        ]
        for (valid, invalid, message) in shape_cases
            @test occursin(message, format_error(replace(minimal_ode, valid => invalid)))
        end

        bad_parameters = replace(
            minimal_ode,
            "\"tspan\": [0, 1]" => "\"tspan\": [0, 1], \"parameters\": []",
        )
        @test occursin(
            "\"parameters\" must be a JSON object",
            format_error(bad_parameters),
        )
        bad_solver = replace(
            minimal_ode,
            "\"tspan\": [0, 1]" => "\"tspan\": [0, 1], \"solver\": []",
        )
        @test occursin("\"solver\" must be a JSON object", format_error(bad_solver))

        bad_state = replace(minimal_ode, "[\"u\"]" => "[1]")
        @test occursin("\"states[1]\" must be a string", format_error(bad_state))
        bad_name = replace(minimal_ode, "\"Minimal\"" => "false")
        @test occursin("\"name\" must be a string", format_error(bad_name))
        bad_integer = replace(
            minimal_ode,
            "\"tspan\": [0, 1]" =>
                "\"tspan\": [0, 1], \"solver\": {\"save_points\": 5.5}",
        )
        @test occursin(
            "\"solver.save_points\" must be an integer",
            format_error(bad_integer),
        )
        bad_number = replace(minimal_ode, "\"initial\": [1]" => "\"initial\": [true]")
        @test occursin("\"initial[1]\" must be a number", format_error(bad_number))
        nonfinite_number = replace(minimal_ode, "\"initial\": [1]" => "\"initial\": [1e400]")
        @test occursin("not valid JSON", format_error(nonfinite_number))

        nonfinite_object = Dict{String,Any}(
            "schema_version" => 1,
            "kind" => "ode_ivp",
            "name" => "Nonfinite",
            "states" => ["u"],
            "rhs" => ["-u"],
            "initial" => [Inf],
            "tspan" => [0, 1],
        )
        nonfinite_error = try
            DiffEqWorkbench._model_from_object(nonfinite_object)
            nothing
        catch caught
            caught
        end
        @test nonfinite_error isa ArgumentError
        @test occursin("\"initial[1]\" must be finite", sprint(showerror, nonfinite_error))

        minimal_poisson = """
        {
          "schema_version": 1,
          "kind": "poisson_2d",
          "name": "Poisson",
          "xspan": [0, 1],
          "yspan": [0, 1],
          "cells": [8, 8],
          "source": "1",
          "boundary": "0"
        }
        """
        @test load_text(minimal_poisson) isa Poisson2DModel
        bad_cells = replace(minimal_poisson, "\"cells\": [8, 8]" => "\"cells\": 8")
        @test occursin("\"cells\" must be a JSON array", format_error(bad_cells))
        unknown_poisson = replace(
            minimal_poisson,
            "\"source\": \"1\"," => "\"source\": \"1\", \"solver\": {},",
        )
        @test occursin(
            "\"project\" contains unknown field: \"solver\"",
            format_error(unknown_poisson),
        )

        state_limit = DiffEqWorkbench.MAX_ODE_STATES
        too_many_states = join(("\"u$i\"" for i in 1:(state_limit + 1)), ",")
        oversized_collection = replace(
            minimal_ode,
            "\"states\": [\"u\"]" => "\"states\": [$too_many_states]",
        )
        @test occursin(
            "\"states\" contains $(state_limit + 1) items; the limit is $state_limit",
            format_error(oversized_collection),
        )

        collection_limit = DiffEqWorkbench.PROJECT_COLLECTION_ITEM_LIMIT
        too_many_parameters = join(
            ("\"p$i\": $i" for i in 1:(collection_limit + 1)),
            ",",
        )
        oversized_parameters = replace(
            minimal_ode,
            "\"tspan\": [0, 1]" =>
                "\"tspan\": [0, 1], \"parameters\": {$too_many_parameters}",
        )
        @test occursin(
            "\"parameters\" contains $(collection_limit + 1) items; " *
            "the limit is $collection_limit",
            format_error(oversized_parameters),
        )

        byte_limit = DiffEqWorkbench.PROJECT_FILE_BYTE_LIMIT
        oversized_path = joinpath(directory, "oversized.json")
        write(oversized_path, fill(UInt8(' '), byte_limit + 1))
        oversized_error = try
            load_project(oversized_path)
            nothing
        catch caught
            caught
        end
        @test oversized_error isa ArgumentError
        @test occursin("limit is $byte_limit bytes", sprint(showerror, oversized_error))
    end
end
