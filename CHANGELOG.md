# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Planned

- Transient PDE workflows.
- Optional external-process adapters, including a Python/FEniCSx adapter.
- Additional domain and boundary-condition tools.

## [0.1.1] - 2026-07-30

### Added

- Responsive background solves with progress reporting and cooperative
  cancellation.
- Native project and export file dialogs with a manual-path fallback.
- Reproducible standalone desktop application builds using PackageCompiler.
- Automated Linux, macOS, and Windows release bundles with checksums.
- Coupled, time-dependent, stiff ODE, and higher-order FEM regression tests.

### Changed

- Expanded long model-field editors and clarified busy and cancellation
  states.
- Enforced bounded project sizes, strict JSON object shapes and keys, solver
  iteration limits, and desktop-scale ODE/PDE output budgets.
- Strengthened atomic persistence, failed-result export checks, and numerical
  result integrity validation.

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

[Unreleased]: https://github.com/jaeHbk/DiffEqWorkbench.jl/compare/v0.1.1...HEAD
[0.1.1]: https://github.com/jaeHbk/DiffEqWorkbench.jl/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/jaeHbk/DiffEqWorkbench.jl/releases/tag/v0.1.0
