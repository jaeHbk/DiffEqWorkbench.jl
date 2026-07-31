# Agent handoff

Updated: 2026-07-31

## Current state

- `main` contains the `DiffEqWorkbench.jl` 0.1.1 release candidate.
- The core remains Julia-only. Python/FEniCSx integration is still planned as
  an optional external-process adapter.
- Julia 1.10.11 passes all 346 tests, including ODE, Gridap, persistence,
  cancellation, validation, and headless Makie UI coverage.
- `app/` contains the GLMakie and NativeFileDialog desktop entry point.
- `packaging/` contains the PackageCompiler build, manifests, license
  collection, and packaged-executable smoke mode.
- `.github/workflows/release.yml` builds Linux, macOS, and Windows archives,
  generates checksums, and publishes tagged releases.

## Where to resume

1. Verify the pushed `main` CI run is green on Julia 1.10 and current Julia.
2. Verify the tag workflow's Linux PackageCompiler build succeeds under Xvfb.
   This local headless host precompiled the full app except GLMakie, which
   correctly required an X display; the workflow supplies one.
3. Enable GitHub private vulnerability reporting so the link in `SECURITY.md`
   is active.
4. After CI is green, create and push annotated tag `v0.1.1`. Confirm the
   GitHub release contains all three platform archives and `SHA256SUMS`.
5. Download one archive, verify its checksum, extract it outside the checkout,
   run `bin/diffeq-workbench --smoke-test`, and manually launch the native UI.

Do not commit `build/`, `packaging/build/`, or the root `Manifest.toml`; they
are ignored local validation output.
