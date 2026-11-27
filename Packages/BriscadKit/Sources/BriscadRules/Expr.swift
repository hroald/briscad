import Foundation

/// Values a rule expression can produce or read from facts.
public enum FactValue: Sendable, Equatable, CustomStringConvertible {
    case number(Double)
    case string(String)
    case bool(Bool)
    case list([FactValue])

    public var description: String {
        switch self {
        case .number(let d): d == d.rounded() && abs(d) < 1e9 ? String(Int(d)) : String(format: "%.2f", d)
        case .string(let s): s
        case .bool(let b): b ? "ja" : "nei"
        case .list(let l): "[" + l.map(\.description).joined(separator: ", ") + "]"
        }
    }

    var asBool: Bool {
        switch self {
        case .bool(let b): b
        case .number(let d): d != 0
        case .string(let s): !s.isEmpty
        case .list(let l): !l.isEmpty
        }
    }

    var asNumber: Double? {
        switch self {
        case .number(let d): d
        case .bool(let b): b ? 1 : 0
        default: nil
        }
    }
}

public typealias Facts = [String: FactValue]

public enum ExprError: Error, Equatable, CustomStringConvertible {
    case syntax(String)
    case unknownIdentifier(String)
    case type(String)

    public var description: String {
        switch self {
        case .syntax(let s): "syntax: \(s)"
        case .unknownIdentifier(let s): "unknown fact: \(s)"
        case .type(let s): "type: \(s)"
        }
    }
}

/// A small, safe expression language for rules:
///   `glass_ratio >= 0.10`, `usage in ["soverom", "oppholdsrom"] and not has_escape_window`,
///   `min(width, height) > 500`, comparisons, arithmetic, and/or/not (also && || !).
public indirect enum Expr: Sendable, Equatable {
    case literal(FactValue)
    case identifier(String)
    case unary(String, Expr)
    case binary(String, Expr, Expr)
    case call(String, [Expr])
    case list([Expr])

    public static func parse(_ text: String) throws -> Expr {
        var p = Parser(tokens: try Lexer.tokenize(text))
        let e = try p.parseOr()
        guard p.atEnd else { throw ExprError.syntax("unexpected token \(p.peek.map { "\($0)" } ?? "")") }
        return e
    }

    public func evaluate(_ facts: Facts) throws -> FactValue {
        switch self {
        case .literal(let v): return v
        case .identifier(let name):
            guard let v = facts[name] else { throw ExprError.unknownIdentifier(name) }
            return v
        case .list(let items): return .list(try items.map { try $0.evaluate(facts) })
        case .unary(let op, let e):
            let v = try e.evaluate(facts)
            switch op {
            case "not": return .bool(!v.asBool)
            case "-":
                guard let d = v.asNumber else { throw ExprError.type("negating \(v)") }
                return .number(-d)
            default: throw ExprError.syntax("unary \(op)")
            }
        case .binary(let op, let l, let r):
            if op == "and" { return .bool(try l.evaluate(facts).asBool && r.evaluate(facts).asBool) }
            if op == "or" { return .bool(try l.evaluate(facts).asBool || r.evaluate(facts).asBool) }
            let a = try l.evaluate(facts), b = try r.evaluate(facts)
            switch op {
            case "==": return .bool(a == b || (a.asNumber != nil && a.asNumber == b.asNumber))
            case "!=": return .bool(!(a == b || (a.asNumber != nil && a.asNumber == b.asNumber)))
            case "in":
                guard case .list(let items) = b else { throw ExprError.type("`in` needs a list") }
                return .bool(items.contains(a))
            default: break
            }
            guard let x = a.asNumber, let y = b.asNumber else { throw ExprError.type("\(op) on \(a), \(b)") }
            switch op {
            case "+": return .number(x + y)
            case "-": return .number(x - y)
            case "*": return .number(x * y)
            case "/": return .number(y == 0 ? .infinity : x / y)
            case "<": return .bool(x < y)
            case "<=": return .bool(x <= y)
            case ">": return .bool(x > y)
            case ">=": return .bool(x >= y)
            default: throw ExprError.syntax("operator \(op)")
            }
        case .call(let name, let args):
            let values = try args.map { try $0.evaluate(facts) }
            let numbers = values.compactMap(\.asNumber)
            switch name {
            case "min": return .number(numbers.min() ?? 0)
            case "max": return .number(numbers.max() ?? 0)
            case "abs": return .number(abs(numbers.first ?? 0))
            case "round": return .number((numbers.first ?? 0).rounded())
            case "count":
                if case .list(let l)? = values.first { return .number(Double(l.count)) }
                return .number(0)
            default: throw ExprError.syntax("function \(name)")
            }
        }
    }

    // MARK: - Lexer and parser

    enum Token: Equatable {
        case number(Double), string(String), identifier(String), op(String), lparen, rparen, lbracket, rbracket, comma
    }

    enum Lexer {
        static func tokenize(_ s: String) throws -> [Token] {
            var out: [Token] = []
            let chars = Array(s)
            var i = 0
            func peek(_ k: Int = 0) -> Character? { i + k < chars.count ? chars[i + k] : nil }
            while i < chars.count {
                let c = chars[i]
                if c.isWhitespace { i += 1; continue }
                if c.isNumber || (c == "." && (peek(1)?.isNumber ?? false)) {
                    var j = i
                    while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                    guard let d = Double(String(chars[i..<j])) else { throw ExprError.syntax("number") }
                    out.append(.number(d))
                    i = j
                    continue
                }
                if c.isLetter || c == "_" {
                    var j = i
                    while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                    let word = String(chars[i..<j])
                    switch word {
                    case "and", "or", "not", "in": out.append(.op(word))
                    case "true": out.append(.identifier("__true"))
                    case "false": out.append(.identifier("__false"))
                    default: out.append(.identifier(word))
                    }
                    i = j
                    continue
                }
                if c == "\"" || c == "'" {
                    var j = i + 1
                    while j < chars.count, chars[j] != c { j += 1 }
                    guard j < chars.count else { throw ExprError.syntax("unterminated string") }
                    out.append(.string(String(chars[(i + 1)..<j])))
                    i = j + 1
                    continue
                }
                let two = i + 1 < chars.count ? String(chars[i...i + 1]) : ""
                if ["<=", ">=", "==", "!=", "&&", "||"].contains(two) {
                    out.append(.op(two == "&&" ? "and" : (two == "||" ? "or" : two)))
                    i += 2
                    continue
                }
                switch c {
                case "(": out.append(.lparen)
                case ")": out.append(.rparen)
                case "[": out.append(.lbracket)
                case "]": out.append(.rbracket)
                case ",": out.append(.comma)
                case "!": out.append(.op("not"))
                case "+", "-", "*", "/", "<", ">": out.append(.op(String(c)))
                default: throw ExprError.syntax("unexpected character \(c)")
                }
                i += 1
            }
            return out
        }
    }

    struct Parser {
        var tokens: [Token]
        var pos = 0
        var atEnd: Bool { pos >= tokens.count }
        var peek: Token? { atEnd ? nil : tokens[pos] }

        mutating func take() -> Token? { defer { pos += 1 }; return peek }

        mutating func expect(_ t: Token) throws {
            guard take() == t else { throw ExprError.syntax("expected \(t)") }
        }

        func isOp(_ names: [String]) -> String? {
            if case .op(let o)? = peek, names.contains(o) { return o }
            return nil
        }

        mutating func parseOr() throws -> Expr {
            var l = try parseAnd()
            while let _ = isOp(["or"]) { _ = take(); l = .binary("or", l, try parseAnd()) }
            return l
        }

        mutating func parseAnd() throws -> Expr {
            var l = try parseNot()
            while let _ = isOp(["and"]) { _ = take(); l = .binary("and", l, try parseNot()) }
            return l
        }

        mutating func parseNot() throws -> Expr {
            if let _ = isOp(["not"]) { _ = take(); return .unary("not", try parseNot()) }
            return try parseComparison()
        }

        mutating func parseComparison() throws -> Expr {
            let l = try parseAdditive()
            if let op = isOp(["<", "<=", ">", ">=", "==", "!=", "in"]) {
                _ = take()
                return .binary(op, l, try parseAdditive())
            }
            return l
        }

        mutating func parseAdditive() throws -> Expr {
            var l = try parseMultiplicative()
            while let op = isOp(["+", "-"]) { _ = take(); l = .binary(op, l, try parseMultiplicative()) }
            return l
        }

        mutating func parseMultiplicative() throws -> Expr {
            var l = try parseUnary()
            while let op = isOp(["*", "/"]) { _ = take(); l = .binary(op, l, try parseUnary()) }
            return l
        }

        mutating func parseUnary() throws -> Expr {
            if let _ = isOp(["-"]) { _ = take(); return .unary("-", try parseUnary()) }
            return try parsePrimary()
        }

        mutating func parsePrimary() throws -> Expr {
            guard let t = take() else { throw ExprError.syntax("unexpected end") }
            switch t {
            case .number(let d): return .literal(.number(d))
            case .string(let s): return .literal(.string(s))
            case .identifier("__true"): return .literal(.bool(true))
            case .identifier("__false"): return .literal(.bool(false))
            case .identifier(let name):
                if peek == .lparen {
                    _ = take()
                    var args: [Expr] = []
                    if peek != .rparen {
                        repeat {
                            args.append(try parseOr())
                            if peek == .comma { _ = take() } else { break }
                        } while true
                    }
                    try expect(.rparen)
                    return .call(name, args)
                }
                return .identifier(name)
            case .lparen:
                let e = try parseOr()
                try expect(.rparen)
                return e
            case .lbracket:
                var items: [Expr] = []
                if peek != .rbracket {
                    repeat {
                        items.append(try parseOr())
                        if peek == .comma { _ = take() } else { break }
                    } while true
                }
                try expect(.rbracket)
                return .list(items)
            default:
                throw ExprError.syntax("unexpected \(t)")
            }
        }
    }
}
