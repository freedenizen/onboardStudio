import Foundation

/// What is wrong with a calculated field's expression, for whoever is typing it (#935): that it cannot be read,
/// or that it can and still gives nothing, having a function or a channel that does not exist.
public struct ExpressionFault: Hashable, Sendable {
    /// In a sentence or two, with what to do about it.
    public let message: String

    /// `nil` for an expression with nothing wrong in it. Whether a file has the channels it names is another
    /// question, which no expression answers.
    public static func of(_ text: String) -> ExpressionFault? {
        do {
            return try Expression(text).fault.map(ExpressionFault.init)
        } catch let error as ExpressionError {
            return ExpressionFault(message: error.explanation)
        } catch {
            return ExpressionFault(message: "This cannot be read as an expression.")
        }
    }
}

extension ExpressionError {
    /// The error as `ExpressionFault` tells it.
    var explanation: String {
        switch self {
        case .unexpectedCharacter("="):
            "Type only what comes after the “=”: the name has a field of its own. To compare two values, use “==”."
        case .unexpectedCharacter("×"): "Use “*” to multiply."
        case .unexpectedCharacter("÷"): "Use “/” to divide."
        case .unexpectedCharacter("−"), .unexpectedCharacter("–"): "Use the hyphen, “-”, for minus."
        case .unexpectedCharacter("&"): "Use “&&” for and."
        case .unexpectedCharacter("|"): "Use “||” for or."
        case .unexpectedCharacter("]"):
            "This “]” closes nothing. A column with a “]” in its name cannot be written here: map it to an attribute, "
                + "and write that."
        case .unexpectedCharacter(let character): "“\(character)” means nothing in an expression."
        case .unexpectedToken(let token) where token.first?.isLetter == true || token.first?.isNumber == true:
            "Something is missing before “\(token)”: a “+” or a “*”, say. A channel with a space in its name goes in "
                + "brackets, as in [aux:Oil temp]."
        case .unexpectedToken(let token): "“\(token)” is out of place: a value is missing before it."
        case .unexpectedEnd: "Something is missing at the end."
        case .unterminatedBracket: "The “[” needs a “]” after the channel’s name."
        case .badNumber(let text): "“\(text)” is not a number."
        case .expected(let what): "A “\(what)” is missing."
        }
    }
}

extension Expression {
    /// The functions there are, with how each is written.
    private static let functions: [String: (counts: ClosedRange<Int>, form: String)] = [
        "abs": (1...1, "abs(value)"), "sqrt": (1...1, "sqrt(value)"), "floor": (1...1, "floor(value)"),
        "ceil": (1...1, "ceil(value)"), "round": (1...1, "round(value)"), "min": (1...Int.max, "min(a, b)"),
        "max": (1...Int.max, "max(a, b)"), "pow": (2...2, "pow(value, power)"),
        "clamp": (3...3, "clamp(value, lowest, highest)"), "if": (3...3, "if(condition, then, otherwise)"),
    ]

    /// The first thing in it that can never have a value.
    fileprivate var fault: String? { Self.fault(in: root) }

    private static func fault(in node: Node) -> String? {
        switch node {
        case .number: return nil
        case .channel(let name): return ChannelRole(identifier: name) == nil ? unknownChannel(name) : nil
        case .unary(_, let value): return fault(in: value)
        case .binary(_, let left, let right): return fault(in: left) ?? fault(in: right)
        case .call(let name, let values):
            guard let function = functions[name] else {
                return "There is no function called “\(name)”. There are "
                    + functions.keys.sorted().formatted(.list(type: .and).locale(Locale(identifier: "en"))) + "."
            }
            guard function.counts.contains(values.count) else { return "“\(name)” is written \(function.form)." }
            return values.lazy.compactMap { fault(in: $0) }.first
        }
    }

    /// Whether it can have a value where only the channels `has` says are there: every one it reads, but for those of
    /// an `if`, of whose two ways one is enough.
    public func canHaveValue(where has: (String) -> Bool) -> Bool { Self.canHaveValue(root, has) }

    private static func canHaveValue(_ node: Node, _ has: (String) -> Bool) -> Bool {
        switch node {
        case .number: return true
        case .channel(let name): return has(name)
        case .unary(_, let value): return canHaveValue(value, has)
        case .binary(_, let left, let right): return canHaveValue(left, has) && canHaveValue(right, has)
        case .call("if", let values) where values.count == 3:
            return canHaveValue(values[0], has) && (canHaveValue(values[1], has) || canHaveValue(values[2], has))
        case .call(_, let values): return values.allSatisfy { canHaveValue($0, has) }
        }
    }

    private static func unknownChannel(_ name: String) -> String {
        let meant = ChannelRole.standardRoles.first {
            [$0.identifier, $0.displayName].contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        if let meant { return "“\(name)” is written \(meant.identifier)." }
        return "There is no channel called “\(name)”. A column of the file that is no attribute goes by its own name, "
            + "as in [aux:\(name)]."
    }

    /// How a channel is written in an expression: by its identifier, in brackets where that has anything in it
    /// that a word here cannot. `nil` for one that cannot be written: the first “]” ends a name.
    public static func reference(to role: ChannelRole) -> String? {
        let identifier = role.identifier
        guard !identifier.contains("]") else { return nil }
        let isWord =
            identifier.first.map { $0.isLetter || $0 == "_" } == true
            && identifier.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == ":" }
        return isWord ? identifier : "[\(identifier)]"
    }
}
