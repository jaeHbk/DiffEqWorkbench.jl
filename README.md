# DiffEqWorkbench.jl

DiffEqWorkbench.jl is a native Julia desktop workbench for building, solving,
and visualizing differential equation models. It combines the SciML ecosystem
for ordinary differential equations, Gridap for finite-element problems, and
Makie for interactive plots in one local application.

Version 0.1.0 focuses on a small, reproducible workflow:

- safely edit first-order ODE systems without evaluating arbitrary Julia code;
- solve and visualize initial-value problems with OrdinaryDiffEq;
- configure and solve a two-dimensional Poisson problem with Gridap;
- save and reopen projects as JSON;
- export tabular solution data as CSV; and
- work entirely on the local machine through a native Makie interface.

## Requirements

- Julia 1.10 or later
- A desktop environment with OpenGL 3.3 or later for the native interface
- Git for a source installation

The first package installation can take several minutes because Julia must
download and precompile the numerical and graphics dependencies.

## Installation

Clone the repository, instantiate the project, and start the workbench:

```sh
git clone https://github.com/jaehunb/DiffEqWorkbench.jl.git
cd DiffEqWorkbench.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=app -e 'using Pkg; Pkg.instantiate()'
bin/diffeq-workbench
```

The root environment contains the headless solver library. The `app`
environment adds GLMakie for the native window, so library and CI use do not
require a display.

On platforms that do not preserve executable permissions, use:

```sh
sh bin/diffeq-workbench
```

For development, load the package from the checked-out environment:

```sh
julia --project=.
```

```julia
using DiffEqWorkbench
```

## First Model

1. Start `bin/diffeq-workbench`.
2. Choose an ODE example.
3. Edit its states, right-hand sides, initial values, parameters, and time
   span.
4. Select **Solve**.
5. Inspect the time-series plot and phase portrait.
6. Enter a destination path, then save the project as JSON or export the
   displayed solution as CSV.

The expression editor accepts arithmetic, model variables, parameters, time,
and an allowlist of mathematical functions. Input is parsed and validated; it
is not passed to Julia's `eval`.

See the [user guide](docs/user-guide.md) for the complete ODE and Poisson
workflows.

## Library Examples

The model, solve, persistence, and export APIs are also available without the
graphical interface:

```julia
using DiffEqWorkbench

model = example_model("Damped oscillator")
assert_valid(model)
result = solve_model(model)

save_project("oscillator.dew.json", model)
export_result_csv("oscillator.csv", result)
```

A Gridap example and guidance for moving data between scripts and the GUI are
available in [examples/README.md](examples/README.md).

## Current Limitations

- The editor supports a restricted mathematical expression language, not
  arbitrary Julia code.
- PDE support is limited to the steady scalar Poisson equation on rectangular
  two-dimensional domains with Dirichlet boundary data.
- Transient PDEs, adaptive meshing, three-dimensional geometry, DAEs, SDEs,
  and parameter estimation are not included.
- Solves run in the application process and cannot currently be cancelled.
  Large models may temporarily make the interface unresponsive.
- Python and FEniCSx are not runtime dependencies. An external Python adapter
  is planned as an optional extension.
- Projects should not be considered a sandbox for untrusted files. Review a
  project before opening it.

## Design

The application is Julia-only in v0.1.0. Model definitions, solver backends,
rendering, and persistence are separated so that optional external adapters
can be added without changing the project format or requiring Python for core
use. See [the architecture document](docs/architecture.md).

## Contributing and Security

Development setup, testing, and pull-request expectations are described in
[CONTRIBUTING.md](CONTRIBUTING.md). Report vulnerabilities according to
[SECURITY.md](SECURITY.md), not through a public issue.

## License

DiffEqWorkbench.jl is available under the [MIT License](LICENSE).
