using CairoMakie
using DiffEqWorkbench
using Test

CairoMakie.activate!()

@testset "DiffEqWorkbench" begin
    include("expression_tests.jl")
    include("validation_tests.jl")
    include("ode_backend_tests.jl")
    include("cancellation_tests.jl")
    include("project_io_tests.jl")

    isfile(joinpath(@__DIR__, "gridap_backend_tests.jl")) &&
        include("gridap_backend_tests.jl")
    isfile(joinpath(@__DIR__, "ui_smoke_tests.jl")) &&
        include("ui_smoke_tests.jl")
end
