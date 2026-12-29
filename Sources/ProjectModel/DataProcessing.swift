import Foundation
import TelemetryKit

/// How a session's data is worked on as its file is read (#935), as one level of the Logbook sets it: a
/// session, or a car for all of its sessions. What a level leaves `nil` it does not set, and the level above
/// is asked. Of these only the calculated fields can be set for all sessions, as the attribute mapping can: a
/// field names columns.
public struct DataProcessing: Hashable, Codable, Sendable {
    // swiftlint:disable discouraged_optional_boolean
    /// Whether speed is worked out from the positions when the file has none.
    public var deriveSpeedFromPosition: Bool?
    /// Whether heading is.
    public var deriveHeadingFromPosition: Bool?
    // swiftlint:enable discouraged_optional_boolean
    /// The rate linear channels are resampled to, Hz. 0 is as recorded, which a session can say over its car's
    /// rate; `nil` says nothing.
    public var resampleHertz: Double?
    /// The moving average's window, in seconds. 0 is off, said over the level above; `nil` says nothing.
    public var smoothingSeconds: Double?
    /// As the level lists them. Two levels put together are in the order they are worked out in.
    public var calculatedFields: [CalculatedFieldSpec]

    public init(
        deriveSpeedFromPosition: Bool? = nil,  // swiftlint:disable:this discouraged_optional_boolean
        deriveHeadingFromPosition: Bool? = nil,  // swiftlint:disable:this discouraged_optional_boolean
        resampleHertz: Double? = nil, smoothingSeconds: Double? = nil, calculatedFields: [CalculatedFieldSpec] = []
    ) {
        self.deriveSpeedFromPosition = deriveSpeedFromPosition
        self.deriveHeadingFromPosition = deriveHeadingFromPosition
        self.resampleHertz = resampleHertz
        self.smoothingSeconds = smoothingSeconds
        self.calculatedFields = calculatedFields
    }

    /// Nothing is set.
    public var isEmpty: Bool { self == DataProcessing() }

    private enum CodingKeys: String, CodingKey {
        case deriveSpeedFromPosition, deriveHeadingFromPosition, resampleHertz, smoothingSeconds, calculatedFields
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        deriveSpeedFromPosition = try c.decodeIfPresent(Bool.self, forKey: .deriveSpeedFromPosition)
        deriveHeadingFromPosition = try c.decodeIfPresent(Bool.self, forKey: .deriveHeadingFromPosition)
        resampleHertz = try c.decodeIfPresent(Double.self, forKey: .resampleHertz)
        smoothingSeconds = try c.decodeIfPresent(Double.self, forKey: .smoothingSeconds)
        calculatedFields = try c.decodeIfPresent([CalculatedFieldSpec].self, forKey: .calculatedFields) ?? []
    }

    /// Only what is set is written.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(deriveSpeedFromPosition, forKey: .deriveSpeedFromPosition)
        try c.encodeIfPresent(deriveHeadingFromPosition, forKey: .deriveHeadingFromPosition)
        try c.encodeIfPresent(resampleHertz, forKey: .resampleHertz)
        try c.encodeIfPresent(smoothingSeconds, forKey: .smoothingSeconds)
        if !calculatedFields.isEmpty { try c.encode(calculatedFields, forKey: .calculatedFields) }
    }

    // MARK: - The levels

    /// This level with what it leaves open taken from `below`: one step of the chain, as
    /// `AttributeMappingTable.filled(from:)` is of the mapping's.
    ///
    /// Two fields of one name are one channel, so the nearer level's is in force, whole: its expression with its
    /// unit. They are worked out one after another, so each comes after those it reads, whichever level those
    /// are of (`inReadingOrder`).
    public func filled(from below: DataProcessing) -> DataProcessing {
        DataProcessing(
            deriveSpeedFromPosition: deriveSpeedFromPosition ?? below.deriveSpeedFromPosition,
            deriveHeadingFromPosition: deriveHeadingFromPosition ?? below.deriveHeadingFromPosition,
            resampleHertz: resampleHertz ?? below.resampleHertz,
            smoothingSeconds: smoothingSeconds ?? below.smoothingSeconds,
            calculatedFields: (below.calculatedFields + calculatedFields).lastOfEachName.inReadingOrder)
    }

    // MARK: - Changing one

    /// This level with what differs between `old` and `new` made `new`'s, where it still is `old`'s; the rest
    /// is somebody else's and stays. As `AttributeMappingTable.changing(_:to:)`, setting by setting and field by
    /// field.
    public func changing(_ old: DataProcessing, to new: DataProcessing) -> DataProcessing {
        func change<Value: Equatable>(_ setting: KeyPath<DataProcessing, Value>) -> Value {
            self[keyPath: setting] == old[keyPath: setting] ? new[keyPath: setting] : self[keyPath: setting]
        }
        return DataProcessing(
            deriveSpeedFromPosition: change(\.deriveSpeedFromPosition),
            deriveHeadingFromPosition: change(\.deriveHeadingFromPosition),
            resampleHertz: change(\.resampleHertz), smoothingSeconds: change(\.smoothingSeconds),
            calculatedFields: calculatedFields.changing(old.calculatedFields, to: new.calculatedFields))
    }
}

extension [CalculatedFieldSpec] {
    /// One of each name: the last, in the place of the first.
    fileprivate var lastOfEachName: [CalculatedFieldSpec] {
        let last = Dictionary(map { ($0.name, $0) }, uniquingKeysWith: { _, later in later })
        var seen: Set<String> = []
        return compactMap { seen.insert($0.name).inserted ? last[$0.name] : nil }
    }

    /// The other fields each one reads, by name.
    private var reads: [String: Set<String>] {
        let names = Set(map(\.name))
        // An expression that cannot be read reads nothing, and gives no channel wherever it stands.
        return Dictionary(
            map { field in
                let roles = (try? Expression(field.expression))?.references.compactMap(ChannelRole.init(identifier:))
                let fields = (roles ?? []).compactMap { role -> String? in
                    guard case .aux(let name) = role, name != field.name, names.contains(name) else { return nil }
                    return name
                }
                return (field.name, Set(fields))
            }, uniquingKeysWith: { _, later in later })
    }

    /// Whether every field comes after all those it reads: then any other such order gives the same. Never so of fields
    /// that read each other in a ring, where it is the order that says which finds the other.
    var isEachAfterItsReads: Bool {
        let reads = reads
        var before: Set<String> = []
        for field in self {
            // Two of one name are one channel, and the last of them is it.
            guard reads[field.name]?.isSubset(of: before) ?? true, before.insert(field.name).inserted else {
                return false
            }
        }
        return true
    }

    /// With each field after those it reads, and otherwise in the order they are in.
    ///
    /// Of fields that read each other in a ring none can come after all it reads. They stay in their order, so
    /// the first reads what the file itself has by that name, or nothing; what only reads one of them still comes
    /// after it. A field that reads its own name reads the file's channel, and waits for nothing.
    fileprivate var inReadingOrder: [CalculatedFieldSpec] {
        let reads = reads
        var (waiting, ordered) = (self, Self())
        /// Every field still waiting that `name` needs, through others too.
        func needs(_ name: String) -> Set<String> {
            let left = Set(waiting.map(\.name))
            var (found, next) = (Set<String>(), [name])
            while let one = next.popLast() {
                for read in (reads[one] ?? []).intersection(left) where found.insert(read).inserted {
                    next.append(read)
                }
            }
            return found
        }
        while !waiting.isEmpty {
            // Whatever it needs needs it in turn: nothing, for a field in no ring.
            let index = waiting.firstIndex { field in
                needs(field.name).allSatisfy { needs($0).contains(field.name) }
            }
            ordered.append(waiting.remove(at: index ?? 0))
        }
        return ordered
    }

    /// A field put back goes near where it was. Where it stands in its level's list does not decide what it can
    /// read (`inReadingOrder`).
    ///
    /// A field renamed is one change: it has the old name and says what it said, and the new name is free, or
    /// nothing is done. Else taking the renaming back would leave a field edited since under the new name and
    /// put the old one beside it.
    fileprivate func changing(_ old: Self, to new: Self) -> Self {
        // As it was left, so the same again, in the same order.
        guard self != old else { return new }
        func named(_ name: String, in fields: Self) -> CalculatedFieldSpec? { fields.first { $0.name == name } }
        var fields = self
        var renamed: Set<String> = []
        if old.count == new.count {
            for (was, becomes) in zip(old, new)
            where named(was.name, in: new) == nil && named(becomes.name, in: old) == nil {
                renamed.formUnion([was.name, becomes.name])
                guard named(becomes.name, in: self) == nil, let index = fields.firstIndex(of: was) else { continue }
                fields[index] = becomes
            }
        }
        for field in old
        where !renamed.contains(field.name) && named(field.name, in: new) != field
            && named(field.name, in: self) == field
        {
            guard let index = fields.firstIndex(of: field) else { continue }
            if let changed = named(field.name, in: new) { fields[index] = changed } else { fields.remove(at: index) }
        }
        for (index, field) in new.enumerated()
        where !renamed.contains(field.name) && named(field.name, in: old) == nil
            && named(field.name, in: self) == nil
        {
            fields.insert(field, at: Swift.min(index, fields.count))
        }
        return fields
    }
}

// MARK: - All sessions

extension DataProcessing {
    /// What is set for all sessions, in Settings beside the attribute mapping: calculated fields, and nothing
    /// else.
    public static func inSettings(_ defaults: UserDefaults = .standard) -> DataProcessing {
        let text = defaults.value(for: Preferences.calculatedFields)
        // Unreadable text is none, as for the mapping: it is not to keep a session from being read.
        let fields = try? JSONDecoder().decode([CalculatedFieldSpec].self, from: Data(text.utf8))
        return DataProcessing(calculatedFields: fields ?? [])
    }

    public func keepInSettings(_ defaults: UserDefaults = .standard) {
        let data = calculatedFields.isEmpty ? nil : try? JSONEncoder().encode(calculatedFields)
        defaults.set(data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "", for: Preferences.calculatedFields)
    }
}

// MARK: - Reading a file

extension DataInputSettings {
    /// Reads the file as `processing`, the whole chain in force, says, and where no level says anything as a
    /// file always was: speed and heading worked out where the file has none, at the rate recorded, not smoothed.
    public mutating func takeProcessing(_ processing: DataProcessing) {
        let usual = DataInputSettings()
        deriveSpeedFromPosition = processing.deriveSpeedFromPosition ?? usual.deriveSpeedFromPosition
        deriveHeadingFromPosition = processing.deriveHeadingFromPosition ?? usual.deriveHeadingFromPosition
        resampleHertz = processing.resampleHertz.flatMap { $0 > 0 ? $0 : nil }
        smoothingSeconds = max(processing.smoothingSeconds ?? usual.smoothingSeconds, 0)
        calculatedFields = processing.calculatedFields
    }
}

// MARK: - A session's

extension LogbookEntry {
    /// What is set for this session itself; empty when nothing is.
    public var ownProcessing: DataProcessing {
        get { processing ?? DataProcessing() }
        set { processing = newValue.isEmpty ? nil : newValue }
    }
}

// MARK: - What Undo calls a change

extension LogbookEditName {
    /// What changed between `old` and `new`, one pair for each level a step changed: "Change Smoothing", "Add
    /// Calculated Field". `nil` for nothing.
    static func processing(_ changes: [(old: DataProcessing, new: DataProcessing)]) -> String? {
        var names: Set<String> = []
        for (old, new) in changes {
            if old.deriveSpeedFromPosition != new.deriveSpeedFromPosition { names.insert("Change Speed from GPS") }
            if old.deriveHeadingFromPosition != new.deriveHeadingFromPosition {
                names.insert("Change Heading from GPS")
            }
            if old.resampleHertz != new.resampleHertz { names.insert("Change Resampling") }
            if old.smoothingSeconds != new.smoothingSeconds { names.insert("Change Smoothing") }
        }
        // Of all the levels together: a field moved from a session to its car is neither added nor removed.
        let old = changes.flatMap(\.old.calculatedFields)
        let new = changes.flatMap(\.new.calculatedFields)
        if changes.contains(where: { $0.old.calculatedFields != $0.new.calculatedFields }) {
            names.insert(
                new.count == old.count
                    ? "Change Calculated Field"
                    : new.count > old.count ? "Add Calculated Field" : "Remove Calculated Field")
        }
        return names.count > 1 ? "Change Processing" : names.first
    }
}
