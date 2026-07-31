# Desktop packaging

Build the native desktop application with Julia 1.10 from the repository root:

```sh
julia +1.10 --project=packaging -e 'using Pkg; Pkg.instantiate()'
julia +1.10 --project=app -e 'using Pkg; Pkg.instantiate()'
julia +1.10 --project=packaging packaging/build_app.jl
```

Run the build on the target operating system and architecture with a working
OpenGL display and a C toolchain supported by Julia. GLMakie initializes its
graphics backend while PackageCompiler builds the system image.

The executable is created at:

```text
packaging/build/DiffEqWorkbench/bin/diffeq-workbench
```

`packaging/build/` is ignored. To place the application elsewhere, set
`DIFFEQ_WORKBENCH_APP_DIR` to an absolute destination path before running the
build script. The default CPU target is `generic`; override it with
`DIFFEQ_WORKBENCH_CPU_TARGET` when producing a machine-specific build.
Release builds use a fresh sysimage. For a faster local packaging check, set
`DIFFEQ_WORKBENCH_INCREMENTAL=true`; do not distribute that validation build.

PackageCompiler applications are platform-specific. Build and test an artifact
separately on each supported operating system and architecture, then archive the
entire `DiffEqWorkbench` directory rather than only its executable.
The bundle includes the project, Julia runtime, and discovered dependency
license notices under `licenses/`.

Verify a packaged executable without opening a window:

```sh
packaging/build/DiffEqWorkbench/bin/diffeq-workbench --smoke-test
```

For source development, use `bin/diffeq-workbench`; it loads the same
`DiffEqWorkbenchApp.julia_main()` entry point as the packaged executable.
