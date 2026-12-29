import Foundation
import TelemetryKit

/// What there is to say of a calculated field while it is typed in the Attributes window (#935): what keeps it
/// from being added, and what the driver may not have meant.
public struct CalculatedFieldCheck: Hashable, Sendable {
    /// The field as it would be kept: without the spaces around what was typed.
    public var field: CalculatedFieldSpec
    /// What is wrong with the name; `nil` for a good one, and for none typed yet.
    public var nameProblem: String?
    /// The same for the expression.
    public var expressionProblem: String?
    /// The field of a level above that this one would be in force instead of.
    public var replaced: ProcessingChain.Replaced?
    /// What it would come to beside the other fields in force, as its row says once it is kept.
    public var reading = CalculatedFieldReading()

    /// Whether it can be kept: a name, and an expression with nothing wrong in it.
    public var isComplete: Bool {
        !field.name.isEmpty && !field.expression.isEmpty && nameProblem == nil && expressionProblem == nil
    }

    /// `original` is the field being changed, or `nil` for a new one; `file` is the one on show, if there is one.
    public init(
        _ typed: CalculatedFieldSpec, changing original: CalculatedFieldSpec?, in chain: ProcessingChain,
        file: CalculatedFieldFile? = nil
    ) {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let field = CalculatedFieldSpec(
            name: trimmed(typed.name), expression: trimmed(typed.expression), unit: trimmed(typed.unit))
        self.field = field
        let taken = chain.own.calculatedFields.contains { $0.name == field.name && $0.name != original?.name }
        if taken {
            nameProblem =
                "There is a field called “\(field.name)” here already. Change that one, or choose another name."
        } else if field.name.contains(where: { "[]".contains($0) }) {
            // An expression has no way to write it.
            nameProblem = "A name cannot have “[” or “]” in it."
        }
        expressionProblem = field.expression.isEmpty ? nil : ExpressionFault.of(field.expression)?.message
        replaced = chain.replaced(byNamed: field.name)
        // Known by the name alone, before there is an expression.
        reading.replacesColumn = file?.has(.aux(field.name)) == true
        guard !field.expression.isEmpty, nameProblem == nil, expressionProblem == nil else { return }
        // Beside the others as they would be with it kept: one renamed is not there by its old name.
        var kept = chain
        kept.own = chain.own.keeping(field, for: original)
        reading = kept.readings(in: file)[field.name] ?? reading
    }

    /// A new field to begin with: nothing in it.
    public static let blank = CalculatedFieldSpec(name: "", expression: "")
}

extension DataProcessing {
    /// With `field` in the place of `original`, or at the end for a new one.
    public func keeping(_ field: CalculatedFieldSpec, for original: CalculatedFieldSpec?) -> DataProcessing {
        var processing = self
        if let index = original.flatMap({ calculatedFields.firstIndex(of: $0) }) {
            processing.calculatedFields[index] = field
        } else {
            processing.calculatedFields.append(field)
        }
        return processing
    }

    public func removing(_ field: CalculatedFieldSpec) -> DataProcessing {
        var processing = self
        if let index = calculatedFields.firstIndex(of: field) { processing.calculatedFields.remove(at: index) }
        return processing
    }
}
