@testset "Safe expressions" begin
    expression = compile_expression("-x^2 + 2*sin(t) + max(p, 1)", ("x", "t", "p"))
    value = evaluate_expression(expression, Dict("x" => 3.0, "t" => pi / 2, "p" => 0.5))
    @test value ≈ -6.0
    @test expression.symbols == Set(["x", "t", "p"])

    right_associative = compile_expression("2^3^2", ())
    @test evaluate_expression(right_associative, Dict{String,Float64}()) == 512.0

    negative_exponent = compile_expression("2^-2", ())
    @test evaluate_expression(negative_exponent, Dict{String,Float64}()) == 0.25

    @test_throws ExpressionError compile_expression("run(`unsafe`)", ())
    @test_throws ExpressionError compile_expression("unknown + 1", ("x",))
    @test_throws ExpressionError compile_expression("sin(1, 2)", ())
    @test_throws ExpressionError compile_expression("", ())
    @test_throws ExpressionError compile_expression("1e999", ())
    @test_throws ExpressionError compile_expression(repeat("1+", 600) * "1", ())
end
