using PackageCompiler
using Pkg

const ROOT = normpath(joinpath(@__DIR__, ".."))
const APP = joinpath(ROOT, "app")
const DESTINATION = get(ENV, "DIFFEQ_WORKBENCH_APP_DIR", joinpath(@__DIR__, "build", "DiffEqWorkbench"))
const CPU_TARGET = get(ENV, "DIFFEQ_WORKBENCH_CPU_TARGET", "generic")
const INCREMENTAL = lowercase(get(ENV, "DIFFEQ_WORKBENCH_INCREMENTAL", "false")) in
                    ("1", "true", "yes")

function copy_license_notices(destination)
    licenses = joinpath(destination, "licenses")
    mkpath(licenses)
    cp(joinpath(ROOT, "LICENSE"), joinpath(destination, "LICENSE.txt"); force=true)

    julia_license = normpath(Sys.BINDIR, "..", "LICENSE.md")
    isfile(julia_license) &&
        cp(julia_license, joinpath(licenses, "Julia-LICENSE.md"); force=true)

    Pkg.activate(APP; io=devnull)
    for (uuid, dependency) in Pkg.dependencies()
        source = dependency.source
        source === nothing && continue
        notices = filter(readdir(source)) do filename
            normalized = lowercase(filename)
            isfile(joinpath(source, filename)) &&
                (startswith(normalized, "license") ||
                 startswith(normalized, "copying") ||
                 startswith(normalized, "notice"))
        end
        isempty(notices) && continue

        package_directory = joinpath(
            licenses,
            replace("$(dependency.name)-$uuid", r"[^A-Za-z0-9_.-]" => "_"),
        )
        mkpath(package_directory)
        for notice in notices
            cp(joinpath(source, notice), joinpath(package_directory, notice); force=true)
        end
    end
    return nothing
end

isdir(DESTINATION) && error(
    "destination already exists: $DESTINATION\n" *
    "Remove it or set DIFFEQ_WORKBENCH_APP_DIR to a new path."
)

mkpath(dirname(DESTINATION))
create_app(
    APP,
    DESTINATION;
    executables = ["diffeq-workbench" => "julia_main"],
    force = false,
    incremental = INCREMENTAL,
    include_transitive_dependencies = true,
    include_lazy_artifacts = true,
    filter_stdlibs = false,
    cpu_target = CPU_TARGET,
)

copy_license_notices(DESTINATION)
println("Desktop application created at: $DESTINATION")
