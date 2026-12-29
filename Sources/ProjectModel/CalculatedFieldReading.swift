import Foundation
import TelemetryKit

/// The file on show in the Attributes window, as a calculated field sees it (#935): the channels there are before
/// any field is worked out.
public struct CalculatedFieldFile: Hashable, Sendable {
    /// What its session is called in a sentence.
    public var name: String
    /// In the order they are listed.
    public var channels: [ChannelRole]
    private var known: Set<ChannelRole>

    public init(name: String, channels: [ChannelRole]) {
        self.name = name
        self.channels = channels
        known = Set(channels)
    }

    public init(name: String, session: TelemetrySession) {
        // A column a field took the name of is a channel still, and in its place in the order.
        self.init(name: name, channels: session.orderedChannels.map(\.role).filter(session.rolesBeforeFields.contains))
        // By the name an earlier build gave it, which an expression can have.
        known.formUnion(session.earlierRoles.filter { known.contains($0.value) }.keys)
    }

    public func has(_ role: ChannelRole) -> Bool {
        known.contains(role) || role.legacyAlias.map(known.contains) == true
    }
}

/// What a calculated field in force comes to with what there is to read (#935). Said of a field in its row and
/// while it is typed, from this one place. None of it keeps a field from being added: another session's file can
/// have what this one has not.
public struct CalculatedFieldReading: Hashable, Sendable {
    /// Why it has no value, or not always one, in sentences; empty when it finds all it reads.
    public var notes: [String] = []
    /// Whether it takes the place of a column of the file, for whatever shows or reads that column.
    public var replacesColumn = false

    public init(notes: [String] = [], replacesColumn: Bool = false) {
        self.notes = notes
        self.replacesColumn = replacesColumn
    }

    public static let replacingColumn = "Replaces the file’s own column of this name"
}

extension ProcessingChain {
    /// The fields in force in the order they are worked out in: what a session is read with.
    private var inForce: [CalculatedFieldSpec] {
        let above = above.reversed().reduce(DataProcessing()) { $1.processing.filled(from: $0) }
        return own.filled(from: above).calculatedFields
    }

    /// What each field in force comes to, by its name; not one whose expression has a fault, which is told as that. `file` is the one on show; with none, only what the fields
    /// say of each other is known.
    public func readings(in file: CalculatedFieldFile?) -> [String: CalculatedFieldReading] {
        let fields = inForce
        let expressions = Dictionary(
            fields.filter { ExpressionFault.of($0.expression) == nil }
                .compactMap { field in (try? TelemetryKit.Expression(field.expression)).map { (field.name, $0) } },
            uniquingKeysWith: { _, later in later })
        let links = FieldLinks(names: fields.map(\.name), expressions: expressions)
        var worked: Set<String> = []
        var readings: [String: CalculatedFieldReading] = [:]
        for field in fields {
            guard let expression = expressions[field.name] else { continue }
            func finds(_ reference: String) -> Bool {
                guard let role = ChannelRole(identifier: reference) else { return false }
                if case .aux(let name) = role, worked.contains(name) { return true }
                return file?.has(role) ?? !links.isField(role)
            }
            let lost = expression.references.filter { !finds($0) }
            let hasValue = expression.canHaveValue(where: finds)
            if hasValue { worked.insert(field.name) }
            readings[field.name] = CalculatedFieldReading(
                notes: links.notes(on: lost, of: field.name, hasValue: hasValue, in: file),
                replacesColumn: hasValue && file?.has(.aux(field.name)) == true)
        }
        return readings
    }
}

/// Which fields in force read which.
private struct FieldLinks {
    let names: [String]
    private let reads: [String: Set<String>]

    init(names: [String], expressions: [String: TelemetryKit.Expression]) {
        self.names = names
        let known = Set(names)
        reads = expressions.mapValues { expression in
            Set(expression.references.compactMap(Self.field(in:))).intersection(known)
        }
    }

    private static func field(in reference: String) -> String? {
        guard case .aux(let name)? = ChannelRole(identifier: reference) else { return nil }
        return name
    }

    func isField(_ role: ChannelRole) -> Bool {
        guard case .aux(let name) = role else { return false }
        return names.contains(name)
    }

    /// Every field `name` needs, through others too; itself among them when it is in a ring.
    private func needs(_ name: String) -> Set<String> {
        var (found, next) = (Set<String>(), [name])
        while let one = next.popLast() {
            for read in reads[one] ?? [] where found.insert(read).inserted { next.append(read) }
        }
        return found
    }

    /// Why the field `name` does not find `lost`, each of which it reads.
    func notes(on lost: [String], of name: String, hasValue: Bool, in file: CalculatedFieldFile?) -> [String] {
        var notes: [String] = []
        var missing: [String] = []
        for reference in lost {
            guard let read = Self.field(in: reference), names.contains(read) else {
                missing.append(reference)
                continue
            }
            let start =
                file.map { "\($0.name) has no column called “\(read)” to start from" }
                ?? "there is nothing to start from without a column called “\(read)” in the file"
            if read == name {
                notes.append("This field reads itself, and \(start).")
            } else if needs(read).contains(name) {
                let ring = names.filter { $0 == name || (needs(name).contains($0) && needs($0).contains(name)) }
                notes.append("\(Self.list(ring, .and)) read each other, and \(start).")
            } else {
                notes.append("It reads “\(read)”, which has no value\(file.map { " in \($0.name)" } ?? "").")
            }
        }
        if let file, !missing.isEmpty {
            let effect = hasValue ? "has no value where it needs that" : "has no value there"
            notes.append("\(file.name) has no \(Self.list(missing, .or)) to read, so this field \(effect).")
        }
        return notes
    }

    private static func list(_ names: [String], _ type: ListFormatStyle<StringStyle, [String]>.ListType) -> String {
        names.map { "“\($0)”" }.formatted(.list(type: type).locale(Locale(identifier: "en")))
    }
}

// MARK: - Choosing a channel

/// A channel an expression can read, and how it is written there (#935).
public struct ReadableChannel: Hashable, Sendable, Identifiable {
    public var role: ChannelRole
    /// `nil` for one whose name an expression has no way to write.
    public var reference: String?
    public var id: String { role.identifier }

    /// The file's channels, then the other fields in force; not `name`, the field being typed, unless the file has
    /// a column called that.
    public static func list(in file: CalculatedFieldFile?, chain: ProcessingChain, typing name: String?) -> [Self] {
        let ofFile = file?.channels ?? []
        let fields = chain.fields.map(\.spec.name).filter { $0 != name }.map(ChannelRole.aux)
            .filter { !ofFile.contains($0) }
        return (ofFile + fields).map { ReadableChannel(role: $0, reference: Expression.reference(to: $0)) }
    }
}
