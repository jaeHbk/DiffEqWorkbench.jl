using Test
using CairoMakie
using Makie
using DiffEqWorkbench

CairoMakie.activate!()

@testset "native workbench UI" begin
    available = DiffEqWorkbench.examples()
    first_model = if available isa AbstractDict || available isa NamedTuple
        last(first(pairs(available)))
    else
        item = first(available)
        item isa Pair ? last(item) :
        item isa Tuple && length(item) == 2 && first(item) isa AbstractString ? last(item) : item
    end

    figure = DiffEqWorkbench.build_workbench(; initial_model = first_model)
    @test figure isa Makie.Figure
    @test Tuple(size(figure.scene)) == (1280, 820)
    @test DiffEqWorkbench._tokens("atan2(v, x), -x") == ["atan2(v, x)", "-x"]

    axes = filter(block -> block isa Makie.Axis, figure.content)
    @test length(axes) == 2

    ode = DiffEqWorkbench.solve_model(DiffEqWorkbench.example_model("Damped oscillator"))
    legend_ref = Ref{Any}(nothing)
    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], ode; legend_ref)
    @test !isempty(axes[1].scene.plots)
    first_legend = legend_ref[]

    output = get(ENV, "DIFFEQWORKBENCH_UI_SNAPSHOT", tempname() * ".png")
    save(output, figure)
    @test isfile(output)
    @test filesize(output) > 0

    field = FieldResult(
        "smoke field",
        [0.0, 0.5, 1.0],
        [0.0, 1.0],
        [0.0 1.0; 1.0 2.0; 0.0 1.0],
        RunStats("smoke", "none", 0.0, 0, true, String[]),
    )
    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], field; legend_ref)
    @test legend_ref[] === nothing
    @test first_legend.parent === nothing
    @test !isempty(axes[2].scene.plots)
    @test axes[1].aspect[] isa Makie.DataAspect

    @test_nowarn DiffEqWorkbench._plot_result!(axes[1], axes[2], ode; legend_ref)
    @test axes[1].aspect[] === nothing
end
