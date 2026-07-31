module DiffEqWorkbench

using JSON3
using Makie
using OrdinaryDiffEq
using Printf
using SciMLBase
import Base: isvalid

include("types.jl")
include("expressions.jl")
include("validation.jl")
include("backends/interface.jl")
include("backends/sciml_backend.jl")
include("backends/gridap_backend.jl")
include("project_io.jl")
include("examples.jl")
include("ui/workbench.jl")

export SCHEMA_VERSION
export AbstractModel, AbstractResult, SolverBackend
export SolverOptions, ODEModel, Poisson2DModel
export RunStats, ODEResult, FieldResult
export SciMLODEBackend, GridapPoissonBackend
export ValidationIssue, ModelValidationError, SolveCancelled
export ExpressionError, CompiledExpression
export compile_expression, evaluate_expression
export validate_model, isvalid, assert_valid
export capabilities, backend_for, solve_model
export save_project, load_project, export_result_csv
export examples, example_model
export build_workbench, launch_workbench, configure_file_dialog!

end
