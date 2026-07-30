const SCHEMA_VERSION = 1

abstract type AbstractModel end
abstract type AbstractResult end
abstract type SolverBackend end

Base.@kwdef struct SolverOptions
    algorithm::String = "auto"
    abstol::Float64 = 1.0e-8
    reltol::Float64 = 1.0e-6
    save_points::Int = 500
    maxiters::Int = 1_000_000
end

Base.@kwdef struct ODEModel <: AbstractModel
    schema_version::Int = SCHEMA_VERSION
    name::String = "Untitled ODE"
    states::Vector{String} = ["u"]
    rhs::Vector{String} = ["-u"]
    initial::Vector{Float64} = [1.0]
    parameters::Dict{String,Float64} = Dict{String,Float64}()
    tspan::Tuple{Float64,Float64} = (0.0, 10.0)
    solver::SolverOptions = SolverOptions()
end

Base.@kwdef struct Poisson2DModel <: AbstractModel
    schema_version::Int = SCHEMA_VERSION
    name::String = "Poisson equation"
    xspan::Tuple{Float64,Float64} = (0.0, 1.0)
    yspan::Tuple{Float64,Float64} = (0.0, 1.0)
    cells::Tuple{Int,Int} = (24, 24)
    source::String = "2*pi^2*sin(pi*x)*sin(pi*y)"
    boundary::String = "0"
    order::Int = 1
    sample_points::Tuple{Int,Int} = (51, 51)
end

struct RunStats
    backend::String
    algorithm::String
    elapsed_seconds::Float64
    steps::Int
    success::Bool
    diagnostics::Vector{String}
end

struct ODEResult <: AbstractResult
    model_name::String
    states::Vector{String}
    times::Vector{Float64}
    values::Matrix{Float64}
    stats::RunStats
end

"""
Scalar field sampled on a tensor grid.

`values[ix, iy]` corresponds to the coordinate `(x[ix], y[iy])`.
"""
struct FieldResult <: AbstractResult
    model_name::String
    x::Vector{Float64}
    y::Vector{Float64}
    values::Matrix{Float64}
    stats::RunStats
end

struct SciMLODEBackend <: SolverBackend end
struct GridapPoissonBackend <: SolverBackend end
