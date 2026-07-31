# Architecture

## Goals

DiffEqWorkbench.jl is a local, Julia-only desktop application. Its core design
priorities are:

- a small installation and execution model with no server or database;
- safe structured models instead of arbitrary Julia evaluation;
- deterministic project persistence and portable result exports;
- independent numerical, persistence, and presentation layers; and
- an extension boundary that can support optional external processes later.

Version 0.1.1 uses OrdinaryDiffEq/SciML for ODE integration, Gridap for finite
elements, JSON3 for persistence, and Makie for the interface and
visualization.

## Component Model

```text
Native Makie interface
        |
Application controller
        |
Model + validation + expression AST
        |
Backend capability contract
     /                   \
SciML ODE backend     Gridap Poisson backend
        |
Result model
     /       \
Makie views  JSON/CSV export
```

The interface owns widgets and display state, but it does not construct solver
objects directly. The controller validates a model, chooses an explicitly
compatible backend, reports progress, and passes a neutral result to plotting
or export code.

## Model Layer

A project contains a schema version, problem kind, model definition, and
solver settings. ODE definitions include named states, parameters,
right-hand-side expressions, initial values, and a time span. Poisson
definitions include the supported rectangular two-dimensional domain, source
expression, Dirichlet boundary expression, and discretization settings.

Expressions are stored as source text for editing and as a validated,
restricted abstract syntax tree for execution. Supported nodes cover numeric
literals, known variables and parameters, arithmetic operators, and an
allowlist of mathematical functions. Validation rejects assignments, macros,
module access, dynamic calls, I/O, and all unknown names.

Project loading follows this sequence:

1. Parse JSON as data.
2. Check the schema version and required fields.
3. Reject unsupported schemas with an actionable error.
4. Build typed model values.
5. Validate expressions and numerical constraints.
6. Make the project available to the controller.

No project field is evaluated as Julia source.

## Solver Backends

Backends are selected by model type and expose declared capabilities. The
v0.1.1 Julia contract is:

```julia
abstract type SolverBackend end

capabilities(backend)
backend_for(model)
solve_model(backend, model; progress=nothing, cancelled=() -> false)
```

`capabilities` identifies supported problem kinds and backend options.
`backend_for` selects a backend for a typed model. `validate_model` performs
model-level checks before dispatch. `solve_model` accepts progress and
cooperative cancellation callbacks and returns an `ODEResult` or
`FieldResult`, including `RunStats`. A backend must not update interface
objects directly.

The ODE backend translates a validated expression tree into an in-place
right-hand side and creates a SciML `ODEProblem`. Solver choice and tolerances
are settings, while accepted steps, termination status, and numerical
diagnostics belong in the result.

The Poisson backend builds the weak form for

```text
-Delta(u) = f
```

on a rectangular two-dimensional domain. It applies a Dirichlet boundary
expression, constructs a Gridap finite-element model, solves the linear
system, and samples the scalar field on a regular output grid.

## Presentation and Concurrency

Makie observables carry view state and rendered data. Solves run on a Julia
worker thread while an asynchronous controller task publishes progress and
completion on the interface event loop. A generation token prevents stale
results from being displayed or exported after model changes. Cancellation is
cooperative: OrdinaryDiffEq terminates through a solver callback, while Gridap
checks between stages because its direct linear solve is not internally
interruptible.

GLMakie is the interactive desktop backend. CairoMakie is used for headless
tests and static export; tests and command-line package loading must not
initialize GLMakie.

## Persistence and Export

JSON is the canonical project format. Every project has a schema version, and
unknown fields or newer schemas fail with an actionable message instead of
being silently ignored. Reads are size-bounded before parsing, collection
sizes and JSON shapes are checked before constructing models, and writes use
same-directory atomic replacement. JSON output should be stable enough for
meaningful source-control review.

CSV export is a derived result format:

- ODE rows contain time and one column per state.
- PDE rows contain point coordinates and scalar field values.

CSV is not a lossless project or mesh format. Backend internals, factorization
objects, functions, and Makie objects are never serialized into projects.

## Desktop Packaging

`app/` is a small `DiffEqWorkbenchApp` package containing the GLMakie,
NativeFileDialog, and `julia_main` entry point. The core package remains
headless. `packaging/build_app.jl` uses PackageCompiler to create a
platform-specific application directory; builds are produced independently on
each target operating system and architecture.

## External Adapter Contract

A future Python adapter is optional and runs in a separate process. The Julia
application communicates through versioned JSON Lines messages:

```text
hello -> capabilities -> validate -> solve
                              |         |
                         validation   progress
                                        |
                                result | error
```

Each message has a protocol version, request identifier, operation, and typed
payload. Large arrays are exchanged through an agreed file format such as
Arrow IPC or HDF5, referenced by the control message. The adapter must support:

- a version and capability handshake;
- validation without starting a solve;
- progress and structured diagnostics;
- cooperative cancellation for adapters that advertise it;
- bounded execution and cleanup; and
- neutral result data compatible with the Julia result model.

An adapter cannot add executable language fragments to the core project
schema. Backend-specific options belong under a namespaced, versioned
extension object. Missing adapters disable only their capabilities; opening
and using Julia-only projects must continue to work.

## Extension Rules

New problem families should add typed model data, validation, `backend_for`
dispatch, capabilities, neutral results, and fixtures before adding interface
controls.
Numerical package objects stay behind backend boundaries. Schema changes
require migration tests, and new expression features require both acceptance
and rejection tests.
