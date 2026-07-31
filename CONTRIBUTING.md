# Contributing to DiffEqWorkbench.jl

Thank you for helping improve DiffEqWorkbench.jl. Contributions should keep
the default application local, Julia-only, reproducible, and safe from
arbitrary expression evaluation.

## Development Setup

Install Julia 1.10 or later, clone the repository, and instantiate the project:

```sh
git clone https://github.com/jaeHbk/DiffEqWorkbench.jl.git
cd DiffEqWorkbench.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=app -e 'using Pkg; Pkg.instantiate()'
```

Start the application with:

```sh
bin/diffeq-workbench
```

Run the test suite before submitting a change:

```sh
julia --project=. -e 'using Pkg; Pkg.test()'
```

The test target activates CairoMakie and includes a headless workbench render.
It does not initialize GLMakie.

Build a local standalone application with:

```sh
julia +1.10 --project=packaging -e 'using Pkg; Pkg.instantiate()'
julia +1.10 --project=app -e 'using Pkg; Pkg.instantiate()'
julia +1.10 --project=packaging packaging/build_app.jl
```

PackageCompiler output is platform-specific and requires a working OpenGL
desktop during the build and manual launch check.

The complete maintainer checklist is in [docs/releasing.md](docs/releasing.md).

## Making Changes

1. Open an issue for significant features or changes to the project schema.
2. Keep changes focused and include tests for new behavior.
3. Update user-facing documentation and `CHANGELOG.md` when appropriate.
4. Preserve compatibility with the oldest supported Julia release.
5. Run tests in a clean project environment.

Use Julia's standard formatting conventions: four-space indentation, explicit
names for public behavior, and docstrings for exported interfaces. Avoid
committing generated result files, local environments, or precompile output.

## Numerical Changes

Solver changes need tests against analytical solutions or established
convergence behavior. State tolerances explicitly and avoid assertions that
depend on a single platform's floating-point details. PDE changes should test
the weak form, boundary treatment, and an appropriate error norm.

Changes to automatic solver selection must document the decision rule and
retain a user override.

## Expression Safety

The model editor must not invoke `eval`, `include`, shell commands, package
loading, filesystem access, network access, or dynamic symbol lookup from user
expressions. Extend the expression grammar through explicit AST nodes and an
allowlist, with rejection tests for unsupported input.

Treat project files as structured data. Schema migrations must be versioned,
deterministic, and tested with fixtures from earlier releases.

## Backend Extensions

New solver backends must implement the capability, selection, solve, progress,
and result contracts described in
[`docs/architecture.md`](docs/architecture.md). Backend-specific values must
not enter the persisted core model without a versioned extension namespace.

External-language integrations belong in optional, separate-process adapters.
They must not make Python or another runtime mandatory for Julia-only use.

## Pull Requests

A pull request should explain the problem, the chosen approach, and how the
change was verified. Include screenshots for visible interface changes and
small reproducible models for numerical changes. CI must pass on Julia 1.10
and the current stable Julia release.

By contributing, you agree that your contribution is licensed under the
project's MIT License.
