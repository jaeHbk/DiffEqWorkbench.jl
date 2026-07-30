# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Planned

- Transient PDE workflows.
- Optional external-process adapters, including a Python/FEniCSx adapter.
- Additional domain and boundary-condition tools.

## [0.1.0] - 2026-07-30

### Added

- Native Julia desktop workbench built with Makie.
- Safe, editable first-order ODE systems with validation.
- OrdinaryDiffEq-based ODE solving and time-series visualization.
- Steady two-dimensional Poisson problems using Gridap.
- Versioned JSON project persistence.
- CSV export for numerical solution data.
- Solve status and error reporting in the application.
- Headless CairoMakie smoke coverage in continuous integration.

[Unreleased]: https://github.com/jaehunb/DiffEqWorkbench.jl/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/jaehunb/DiffEqWorkbench.jl/releases/tag/v0.1.0
