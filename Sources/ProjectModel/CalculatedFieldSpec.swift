import Foundation

/// A user-defined channel: `name` becomes `aux:<name>`, `expression` uses the calculated-field
/// language (`speed * 3.6`, `if(rpm > 6500, 1, 0)`, `[aux:Oil temp] - coolant`).
public struct CalculatedFieldSpec: Hashable, Codable, Sendable {
    public var name: String
    public var expression: String
    public var unit: String

    public init(name: String, expression: String, unit: String = "") {
        self.name = name
        self.expression = expression
        self.unit = unit
    }
}
