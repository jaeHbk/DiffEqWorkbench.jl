"""
Error raised when a mathematical expression cannot be parsed or evaluated.

Expressions use a deliberately small grammar and are never passed to `eval`.
"""
struct ExpressionError <: Exception
    message::String
    source::String
    position::Int
end

function Base.showerror(io::IO, err::ExpressionError)
    print(io, err.message)
    if err.position > 0
        print(io, " at character ", err.position)
    end
    isempty(err.source) || print(io, " in \"", err.source, "\"")
end

abstract type ExpressionNode end

struct NumberNode <: ExpressionNode
    value::Float64
end

struct VariableNode <: ExpressionNode
    name::String
end

struct UnaryNode <: ExpressionNode
    operator::Char
    argument::ExpressionNode
end

struct BinaryNode <: ExpressionNode
    operator::Char
    left::ExpressionNode
    right::ExpressionNode
end

struct CallNode <: ExpressionNode
    name::String
    arguments::Vector{ExpressionNode}
end

struct CompiledExpression
    source::String
    root::ExpressionNode
    symbols::Set{String}
end

struct ExpressionToken
    kind::Symbol
    text::String
    value::Float64
    position::Int
end

const UNARY_FUNCTIONS = Set([
    "abs", "acos", "asin", "atan", "ceil", "cos", "cosh", "exp", "floor",
    "log", "log10", "sign", "sin", "sinh", "sqrt", "tan", "tanh",
])
const BINARY_FUNCTIONS = Set(["atan2", "max", "min"])
const EXPRESSION_CONSTANTS = Dict("pi" => Float64(pi), "e" => Float64(MathConstants.e))
const MAX_EXPRESSION_LENGTH = 4096
const MAX_EXPRESSION_TOKENS = 1024

_is_identifier_start(c::Char) = isascii(c) && (isletter(c) || c == '_')
_is_identifier_part(c::Char) = isascii(c) && (isletter(c) || isdigit(c) || c == '_')

function _tokenize_expression(source::String)
    chars = collect(source)
    tokens = ExpressionToken[]
    i = 1

    while i <= length(chars)
        c = chars[i]
        if isspace(c)
            i += 1
        elseif c in ('+', '-', '*', '/', '^', '(', ')', ',')
            kind = c == '(' ? :left_parenthesis :
                   c == ')' ? :right_parenthesis :
                   c == ',' ? :comma : :operator
            push!(tokens, ExpressionToken(kind, string(c), NaN, i))
            i += 1
        elseif isdigit(c) || c == '.'
            start = i
            saw_digit = false
            while i <= length(chars) && isdigit(chars[i])
                saw_digit = true
                i += 1
            end
            if i <= length(chars) && chars[i] == '.'
                i += 1
                while i <= length(chars) && isdigit(chars[i])
                    saw_digit = true
                    i += 1
                end
            end
            saw_digit || throw(ExpressionError("Expected a number", source, start))
            if i <= length(chars) && chars[i] in ('e', 'E')
                exponent_position = i
                i += 1
                if i <= length(chars) && chars[i] in ('+', '-')
                    i += 1
                end
                exponent_start = i
                while i <= length(chars) && isdigit(chars[i])
                    i += 1
                end
                exponent_start == i &&
                    throw(ExpressionError("Expected digits after exponent", source, exponent_position))
            end
            text = String(chars[start:(i - 1)])
            value = tryparse(Float64, text)
            value === nothing &&
                throw(ExpressionError("Invalid number \"$text\"", source, start))
            isfinite(value) ||
                throw(ExpressionError("Number must be finite", source, start))
            push!(tokens, ExpressionToken(:number, text, value, start))
        elseif _is_identifier_start(c)
            start = i
            i += 1
            while i <= length(chars) && _is_identifier_part(chars[i])
                i += 1
            end
            text = String(chars[start:(i - 1)])
            push!(tokens, ExpressionToken(:identifier, text, NaN, start))
        else
            throw(ExpressionError("Unsupported character \"$c\"", source, i))
        end
    end

    length(tokens) <= MAX_EXPRESSION_TOKENS ||
        throw(ExpressionError(
            "Expression exceeds the $MAX_EXPRESSION_TOKENS-token limit",
            source,
            length(chars),
        ))
    push!(tokens, ExpressionToken(:end_of_input, "", NaN, length(chars) + 1))
    return tokens
end

mutable struct ExpressionParser
    source::String
    tokens::Vector{ExpressionToken}
    current::Int
    allowed_symbols::Set{String}
    used_symbols::Set{String}
end

_peek(parser::ExpressionParser) = parser.tokens[parser.current]

function _advance!(parser::ExpressionParser)
    token = _peek(parser)
    parser.current += 1
    return token
end

function _match!(parser::ExpressionParser, kind::Symbol, text::Union{Nothing,String}=nothing)
    token = _peek(parser)
    if token.kind == kind && (text === nothing || token.text == text)
        _advance!(parser)
        return true
    end
    return false
end

function _expect!(parser::ExpressionParser, kind::Symbol, message::String)
    token = _peek(parser)
    token.kind == kind || throw(ExpressionError(message, parser.source, token.position))
    return _advance!(parser)
end

function _parse_primary!(parser::ExpressionParser)::ExpressionNode
    token = _peek(parser)
    if token.kind == :number
        _advance!(parser)
        return NumberNode(token.value)
    elseif token.kind == :identifier
        _advance!(parser)
        name = token.text
        if _match!(parser, :left_parenthesis)
            arguments = ExpressionNode[]
            if !_match!(parser, :right_parenthesis)
                while true
                    push!(arguments, _parse_additive!(parser))
                    _match!(parser, :right_parenthesis) && break
                    _expect!(parser, :comma, "Expected ',' or ')' after function argument")
                end
            end
            if name in UNARY_FUNCTIONS
                length(arguments) == 1 ||
                    throw(ExpressionError("$name expects one argument", parser.source, token.position))
            elseif name in BINARY_FUNCTIONS
                length(arguments) == 2 ||
                    throw(ExpressionError("$name expects two arguments", parser.source, token.position))
            else
                throw(ExpressionError("Unsupported function \"$name\"", parser.source, token.position))
            end
            return CallNode(name, arguments)
        elseif haskey(EXPRESSION_CONSTANTS, name)
            return NumberNode(EXPRESSION_CONSTANTS[name])
        elseif name in parser.allowed_symbols
            push!(parser.used_symbols, name)
            return VariableNode(name)
        else
            throw(ExpressionError("Unknown symbol \"$name\"", parser.source, token.position))
        end
    elseif _match!(parser, :left_parenthesis)
        expression = _parse_additive!(parser)
        _expect!(parser, :right_parenthesis, "Expected ')'")
        return expression
    end
    throw(ExpressionError("Expected a number, symbol, function, or '('", parser.source, token.position))
end

function _parse_power!(parser::ExpressionParser)::ExpressionNode
    expression = _parse_primary!(parser)
    if _match!(parser, :operator, "^")
        expression = BinaryNode('^', expression, _parse_unary!(parser))
    end
    return expression
end

function _parse_unary!(parser::ExpressionParser)::ExpressionNode
    if _match!(parser, :operator, "+")
        return UnaryNode('+', _parse_unary!(parser))
    elseif _match!(parser, :operator, "-")
        return UnaryNode('-', _parse_unary!(parser))
    end
    return _parse_power!(parser)
end

function _parse_multiplicative!(parser::ExpressionParser)::ExpressionNode
    expression = _parse_unary!(parser)
    while _peek(parser).kind == :operator && _peek(parser).text in ("*", "/")
        operator = only(_advance!(parser).text)
        expression = BinaryNode(operator, expression, _parse_unary!(parser))
    end
    return expression
end

function _parse_additive!(parser::ExpressionParser)::ExpressionNode
    expression = _parse_multiplicative!(parser)
    while _peek(parser).kind == :operator && _peek(parser).text in ("+", "-")
        operator = only(_advance!(parser).text)
        expression = BinaryNode(operator, expression, _parse_multiplicative!(parser))
    end
    return expression
end

"""
    compile_expression(source, allowed_symbols)

Parse a mathematical expression using an allowlist of variable names. Supported
operators are `+`, `-`, `*`, `/`, and `^`; common elementary functions are
available. No Julia code is generated or evaluated.
"""
function compile_expression(source::AbstractString, allowed_symbols)
    text = String(strip(String(source)))
    isempty(text) && throw(ExpressionError("Expression cannot be empty", text, 1))
    length(text) <= MAX_EXPRESSION_LENGTH ||
        throw(ExpressionError(
            "Expression exceeds the $MAX_EXPRESSION_LENGTH-character limit",
            text,
            MAX_EXPRESSION_LENGTH + 1,
        ))
    allowed = Set(String(symbol) for symbol in allowed_symbols)
    parser = ExpressionParser(text, _tokenize_expression(text), 1, allowed, Set{String}())
    root = _parse_additive!(parser)
    token = _peek(parser)
    token.kind == :end_of_input ||
        throw(ExpressionError("Unexpected token \"$(token.text)\"", text, token.position))
    return CompiledExpression(text, root, parser.used_symbols)
end

_lookup_value(environment::AbstractDict, name::String) =
    haskey(environment, name) ? environment[name] :
    haskey(environment, Symbol(name)) ? environment[Symbol(name)] :
    throw(ExpressionError("No value supplied for \"$name\"", "", 0))

function _evaluate_expression(node::NumberNode, lookup)
    return node.value
end

function _evaluate_expression(node::VariableNode, lookup)
    value = lookup(node.name)
    value isa Real ||
        throw(ExpressionError("Value for \"$(node.name)\" is not real", "", 0))
    return value
end

function _evaluate_expression(node::UnaryNode, lookup)
    value = _evaluate_expression(node.argument, lookup)
    return node.operator == '-' ? -value : value
end

function _evaluate_expression(node::BinaryNode, lookup)
    left = _evaluate_expression(node.left, lookup)
    right = _evaluate_expression(node.right, lookup)
    node.operator == '+' && return left + right
    node.operator == '-' && return left - right
    node.operator == '*' && return left * right
    node.operator == '/' && return left / right
    node.operator == '^' && return left^right
    throw(ExpressionError("Unsupported operator \"$(node.operator)\"", "", 0))
end

function _evaluate_expression(node::CallNode, lookup)
    values = [_evaluate_expression(argument, lookup) for argument in node.arguments]
    name = node.name
    name == "abs" && return abs(values[1])
    name == "acos" && return acos(values[1])
    name == "asin" && return asin(values[1])
    name == "atan" && return atan(values[1])
    name == "atan2" && return atan(values[1], values[2])
    name == "ceil" && return ceil(values[1])
    name == "cos" && return cos(values[1])
    name == "cosh" && return cosh(values[1])
    name == "exp" && return exp(values[1])
    name == "floor" && return floor(values[1])
    name == "log" && return log(values[1])
    name == "log10" && return log10(values[1])
    name == "max" && return max(values[1], values[2])
    name == "min" && return min(values[1], values[2])
    name == "sign" && return sign(values[1])
    name == "sin" && return sin(values[1])
    name == "sinh" && return sinh(values[1])
    name == "sqrt" && return sqrt(values[1])
    name == "tan" && return tan(values[1])
    name == "tanh" && return tanh(values[1])
    throw(ExpressionError("Unsupported function \"$name\"", "", 0))
end

function evaluate_expression(expression::CompiledExpression, environment::AbstractDict)
    return _evaluate_expression(expression.root, name -> _lookup_value(environment, name))
end

function evaluate_expression(expression::CompiledExpression, lookup::Function)
    return _evaluate_expression(expression.root, lookup)
end
