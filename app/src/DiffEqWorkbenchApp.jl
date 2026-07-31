module DiffEqWorkbenchApp

using DiffEqWorkbench
using NativeFileDialog

const PROJECT_FILTER = "json"
const CSV_FILTER = "csv"

function _ensure_extension(path::AbstractString, extension::AbstractString)
    endswith(lowercase(path), extension) ? String(path) : String(path) * extension
end

function _open_project(default_path::AbstractString = "")
    directory = isempty(default_path) ? pwd() : dirname(abspath(default_path))
    path = pick_file(directory; filterlist = PROJECT_FILTER)
    isempty(path) ? nothing : String(path)
end

function _save_project(default_path::AbstractString = "")
    path = isempty(default_path) ? joinpath(pwd(), "diffeq-workbench.json") : abspath(default_path)
    selected = save_file(dirname(path); filterlist = PROJECT_FILTER)
    isempty(selected) ? nothing : _ensure_extension(selected, ".json")
end

function _export_csv(default_path::AbstractString = "")
    path = isempty(default_path) ? joinpath(pwd(), "diffeq-workbench.csv") : abspath(default_path)
    selected = save_file(dirname(path); filterlist = CSV_FILTER)
    isempty(selected) ? nothing : _ensure_extension(selected, ".csv")
end

function configure_native_file_dialog!()
    isdefined(DiffEqWorkbench, :configure_file_dialog!) || return false
    configure = getproperty(DiffEqWorkbench, :configure_file_dialog!)
    configure(;
        open_project = _open_project,
        save_project = _save_project,
        export_csv = _export_csv,
    )
    true
end

function run()
    @eval import GLMakie
    GLMakie.activate!()
    configure_native_file_dialog!()
    DiffEqWorkbench.launch_workbench()
    nothing
end

function julia_main()::Cint
    try
        if "--smoke-test" in ARGS
            configure_native_file_dialog!() || error("file-dialog integration is unavailable")
            return 0
        end
        run()
        return 0
    catch error
        Base.display_error(Base.catch_stack())
        return 1
    end
end

export configure_native_file_dialog!, julia_main, run

end
