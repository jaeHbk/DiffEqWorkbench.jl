using Gridap

const _GRIDAP_EXPRESSION_SYMBOLS = Set((:x, :y))

function _validate_poisson_model(model::Poisson2DModel)
    x0, x1 = Float64.(model.xspan)
    y0, y1 = Float64.(model.yspan)
    nx, ny = Int.(model.cells)
    sx, sy = Int.(model.sample_points)
    order = Int(model.order)

    all(isfinite, (x0, x1, y0, y1)) ||
        throw(ArgumentError("domain bounds must be finite"))
    x0 < x1 || throw(ArgumentError("xspan must be strictly increasing"))
    y0 < y1 || throw(ArgumentError("yspan must be strictly increasing"))
    nx > 0 && ny > 0 ||
        throw(ArgumentError("cells must contain two positive integers"))
    sx >= 2 && sy >= 2 ||
        throw(ArgumentError("sample_points must contain integers of at least 2"))
    order > 0 || throw(ArgumentError("finite-element order must be positive"))

    return (x0, x1), (y0, y1), (nx, ny), (sx, sy), order
end

function _gridap_scalar(compiled, x::Real, y::Real)
    value = evaluate_expression(
        compiled,
        Dict{Symbol,Float64}(:x => Float64(x), :y => Float64(y)),
    )
    result = Float64(value)
    isfinite(result) ||
        throw(DomainError(result, "PDE expression returned a non-finite value"))
    return result
end

function _is_domain_boundary(
    x::Float64,
    y::Float64,
    xspan::Tuple{Float64,Float64},
    yspan::Tuple{Float64,Float64},
)
    scale = max(abs(xspan[1]), abs(xspan[2]), abs(yspan[1]), abs(yspan[2]), 1.0)
    atol = 64 * eps(scale)
    return isapprox(x, xspan[1]; atol=atol, rtol=0.0) ||
           isapprox(x, xspan[2]; atol=atol, rtol=0.0) ||
           isapprox(y, yspan[1]; atol=atol, rtol=0.0) ||
           isapprox(y, yspan[2]; atol=atol, rtol=0.0)
end

function solve_model(
    ::GridapPoissonBackend,
    model::Poisson2DModel;
    progress=nothing,
)
    started_at = time_ns()
    _report_progress(progress, 0.02, "Validating Poisson problem")

    assert_valid(model)
    xspan, yspan, cells, sample_points, order = _validate_poisson_model(model)
    source_expression = compile_expression(model.source, _GRIDAP_EXPRESSION_SYMBOLS)
    boundary_expression = compile_expression(model.boundary, _GRIDAP_EXPRESSION_SYMBOLS)

    source(point) = _gridap_scalar(source_expression, point[1], point[2])
    boundary(point) = _gridap_scalar(boundary_expression, point[1], point[2])

    _report_progress(progress, 0.12, "Building Cartesian mesh")
    domain = (xspan[1], xspan[2], yspan[1], yspan[2])
    discrete_model = CartesianDiscreteModel(domain, cells)

    _report_progress(progress, 0.25, "Constructing finite-element spaces")
    reference_element = ReferenceFE(lagrangian, Float64, order)
    test_space = TestFESpace(
        discrete_model,
        reference_element;
        conformity=:H1,
        dirichlet_tags="boundary",
    )
    trial_space = TrialFESpace(test_space, boundary)
    triangulation = Triangulation(discrete_model)
    measure = Measure(triangulation, max(2 * order, 2))

    stiffness(u, v) = ∫(∇(v) ⋅ ∇(u)) * measure
    load(v) = ∫(v * source) * measure

    _report_progress(progress, 0.45, "Assembling finite-element system")
    operator = AffineFEOperator(stiffness, load, trial_space, test_space)

    _report_progress(progress, 0.65, "Solving finite-element system")
    solution = Gridap.solve(operator)

    _report_progress(progress, 0.82, "Sampling finite-element solution")
    xs = collect(range(xspan[1], xspan[2]; length=sample_points[1]))
    ys = collect(range(yspan[1], yspan[2]; length=sample_points[2]))
    values = Matrix{Float64}(undef, length(xs), length(ys))

    for (iy, y) in enumerate(ys), (ix, x) in enumerate(xs)
        values[ix, iy] = if _is_domain_boundary(x, y, xspan, yspan)
            _gridap_scalar(boundary_expression, x, y)
        else
            Float64(solution(Gridap.Point(x, y)))
        end
    end
    all(isfinite, values) ||
        throw(ErrorException("Gridap produced non-finite sampled field values"))

    elapsed_seconds = (time_ns() - started_at) / 1.0e9
    diagnostics = String[
        "Solved -Delta(u) = f with Dirichlet boundary data",
        "Cartesian mesh: $(cells[1]) x $(cells[2]) cells",
        "Lagrange element order: $order",
        "Free degrees of freedom: $(num_free_dofs(test_space))",
    ]
    stats = RunStats(
        "Gridap",
        "Galerkin FEM (Lagrange P$order)",
        elapsed_seconds,
        1,
        true,
        diagnostics,
    )

    _report_progress(progress, 1.0, "Poisson solve complete")
    return FieldResult(model.name, xs, ys, values, stats)
end
