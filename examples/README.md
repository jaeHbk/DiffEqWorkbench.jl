# Examples

These examples use the numerical libraries in the DiffEqWorkbench project
environment. Run them from the repository root after `Pkg.instantiate()`.
They are useful for checking a model independently of the graphical editor.

## DiffEqWorkbench Library API

Create, validate, solve, save, and export a model without opening a window:

```julia
using DiffEqWorkbench

model = ODEModel(
    name = "Exponential decay",
    states = ["u"],
    rhs = ["-rate*u"],
    initial = [2.0],
    parameters = Dict("rate" => 0.5),
    tspan = (0.0, 4.0),
    solver = SolverOptions(algorithm = "tsit5", save_points = 101),
)

assert_valid(model)
result = solve_model(model)
save_project("decay.dew.json", model)
export_result_csv("decay.csv", result)
```

## Damped Oscillator with OrdinaryDiffEq

Start Julia with `julia --project=.` and run:

```julia
using OrdinaryDiffEq

function oscillator!(du, u, p, t)
    omega, damping = p
    du[1] = u[2]
    du[2] = -(omega^2) * u[1] - damping * u[2]
    return nothing
end

problem = ODEProblem(
    oscillator!,
    [1.0, 0.0],
    (0.0, 20.0),
    (2.0, 0.1),
)
solution = solve(
    problem,
    Tsit5();
    reltol = 1e-7,
    abstol = 1e-9,
    saveat = 0.05,
)

println("final state: ", solution.u[end])
```

The equivalent graphical model has states `x` and `v`, right-hand sides `v`
and `-(omega^2) * x - damping * v`, and the same parameters, initial values,
and time span.

## Poisson Equation with Gridap

This solves `-Delta(u) = f` on the unit square with zero Dirichlet data. The
manufactured exact solution is `sin(pi*x) * sin(pi*y)`.

```julia
using Gridap

n = 32
model = CartesianDiscreteModel((0, 1, 0, 1), (n, n))
order = 1
reference_element = ReferenceFE(lagrangian, Float64, order)
test_space = TestFESpace(
    model,
    reference_element;
    conformity = :H1,
    dirichlet_tags = "boundary",
)
trial_space = TrialFESpace(test_space, 0.0)

degree = 2
triangulation = Triangulation(model)
measure = Measure(triangulation, degree)

source(x) = 2pi^2 * sinpi(x[1]) * sinpi(x[2])
bilinear(u, v) = ∫(∇(v) ⋅ ∇(u)) * measure
linear(v) = ∫(v * source) * measure

operator = AffineFEOperator(bilinear, linear, trial_space, test_space)
solution = solve(operator)

exact(x) = sinpi(x[1]) * sinpi(x[2])
error_l2 = sqrt(sum(∫((solution - exact) * (solution - exact)) * measure))
println("L2 error: ", error_l2)
```

In the graphical workflow, choose a unit-square Poisson model, set the source
to `2 * pi^2 * sin(pi*x) * sin(pi*y)`, and apply zero Dirichlet data to every
side.

## Reproducibility

Keep the workbench JSON project as the authoritative editable model. CSV
exports are convenient for downstream plotting and statistics but do not
retain the complete solver configuration or finite-element mesh. Record the
DiffEqWorkbench version, Julia version, tolerances, and mesh resolution with
published results.
