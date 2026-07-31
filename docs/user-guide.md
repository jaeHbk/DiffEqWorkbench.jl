# User Guide

## Starting the Workbench

From the repository root, instantiate the Julia environment once:

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=app -e 'using Pkg; Pkg.instantiate()'
```

Then launch the native application:

```sh
bin/diffeq-workbench
```

The launcher selects the dedicated `app` environment automatically. Starting
the application for the first time may be slower while packages precompile.

## Workspace

The workbench is organized around editable model fields, actions, and two
result plots. Errors are shown in the status area after an action.

Save work regularly as a JSON project. Results can be recomputed from the
model and settings; CSV exports are intended for analysis and publication,
not as project backups.

## ODE Systems

An ODE model represents a first-order system

```text
du_i/dt = f_i(t, u, p)
```

with one equation and initial value per state.

### Damped Oscillator

Choose the **Damped oscillator** example and use:

| Item | Value |
| ---- | ----- |
| States | `x`, `v` |
| Parameters | `omega = 2.0`, `zeta = 0.08` |
| `dx/dt` | `v` |
| `dv/dt` | `-2*zeta*omega*v - omega^2*x` |
| Initial values | `x = 1.0`, `v = 0.0` |
| Time span | `0.0` to `15.0` |

Select **Solve**. The result view plots both states against time and shows a
phase portrait. Solver algorithm and tolerance changes are available through
the library API.

### Expression Rules

Expressions may contain numeric literals, `t`, declared states, declared
parameters, arithmetic operators, parentheses, and supported mathematical
functions shown by the editor. Names are case-sensitive.

The following are intentionally unsupported:

- assignments and function definitions;
- arbitrary Julia calls, macros, or module-qualified names;
- filesystem, process, package, and network operations; and
- undeclared identifiers.

Reformulate higher-order equations as first-order systems. For example,
`x'' = -x` becomes `x' = v` and `v' = -x`.

## Poisson 2D

The Poisson workflow solves a steady scalar problem of the form

```text
-Delta(u) = f
```

on a supported two-dimensional domain.

### Manufactured-Solution Example

Choose a unit-square domain and set:

| Item | Value |
| ---- | ----- |
| Domain | `[0, 1] x [0, 1]` |
| Source `f(x, y)` | `2 * pi^2 * sin(pi*x) * sin(pi*y)` |
| Boundary expression | `0` on every side |

The exact solution is `sin(pi*x) * sin(pi*y)`, which is useful for checking
mesh convergence. Solve on a coarse mesh first, then increase resolution and
confirm that the field becomes smoother and the error decreases.

Very fine meshes can consume substantial memory. Increase resolution
gradually. **Cancel** requests cooperative cancellation. Gridap's direct
linear solve cannot be interrupted internally, so cancellation during that
stage is applied as soon as the solve returns.

Version 0.1.1 does not support transient PDEs, three-dimensional geometry,
adaptive refinement, or general user-authored weak forms.

## Projects

Use **Save Project** to write the current model and solver settings to a
versioned JSON file. **Load Project** validates the file and reports
unsupported schema versions or malformed fields.

The **Open...**, **Save As...**, and **CSV...** controls use native file
dialogs in the desktop application. The path textbox remains available for
precise or scripted destinations and as a fallback when native dialogs are
not configured.

Project files contain structured model data, not executable Julia source.
Files are limited to 2 MiB, require known fields and JSON shapes, and are
validated against desktop computation budgets before solving. Nevertheless,
only open files from sources you trust: the desktop application and its
dependencies have the permissions of your user account.

For reproducible work:

1. Keep the JSON project under version control.
2. Record the DiffEqWorkbench release and Julia version.
3. Retain solver tolerances and mesh settings in the project.
4. Export the final numerical result separately.

## CSV Export

For an ODE result, CSV contains a time column followed by one column for each
state. For a Poisson result, rows contain spatial coordinates and the scalar
field value. Column names derive from validated model names.

CSV does not preserve the finite-element mesh, solver state, project
configuration, or full floating-point metadata. Use the JSON project to
reproduce a run.

## Troubleshooting

### The window does not open

Confirm that the session has a graphical display and working OpenGL drivers.
Remote or headless sessions cannot run the GLMakie interface directly. CI and
static rendering use CairoMakie instead.

### Package loading is slow

The initial run compiles Julia packages. Let it finish once; later launches
reuse the precompile cache. Run `Pkg.instantiate()` again after dependency
updates.

### The model does not validate

Check that every equation and initial value is present, all identifiers are
declared, the time span is increasing, and numerical settings are finite and
positive where required. For Poisson problems, ensure boundary conditions
cover the required boundary.

### The solve fails or is inaccurate

Read the termination reason and diagnostics first. Verify the equations and
initial or boundary data, then try smaller tolerances for ODEs or a finer mesh
for the Poisson problem. A convergence study is more informative than relying
on a single numerical result.

### Cancellation takes time

ODE integration checks the cancellation request at solver steps. The Poisson
workflow checks between mesh, assembly, solve, and sampling stages. A direct
Gridap linear solve must finish before the request can be observed.
