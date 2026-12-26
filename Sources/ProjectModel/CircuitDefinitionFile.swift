import Foundation

/// A track definition as someone handed it over (#934): what is in the file, and what reading it left out, which the
/// definition alone does not say.
public struct ReceivedDefinition: Sendable, Equatable {
    public var definition: TrackDefinition
    /// The file says how a lap is divided. One without the key is read as three equal parts, which nobody chose.
    public var saysSectors: Bool
    /// It has edges that cannot be a circuit's.
    public var hasUnsoundEdges: Bool

    public init(from url: URL) throws { try self.init(Data(contentsOf: url)) }

    public init(_ data: Data) throws {
        definition = try TrackLibrary.read(data)
        let keys = try JSONDecoder().decode(Keys.self, from: data)
        (saysSectors, hasUnsoundEdges) = (keys.hasSectors, keys.hasEdges && definition.edges == nil)
    }

    private enum Key: String, CodingKey { case sectors, edges }

    private struct Keys: Decodable {
        let hasSectors: Bool
        let hasEdges: Bool

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            func has(_ key: Key) throws -> Bool { try c.contains(key) && !c.decodeNil(forKey: key) }
            (hasSectors, hasEdges) = try (has(.sectors), has(.edges))
        }
    }

    /// "asks for 40 sectors, and a lap can have 12 at most", for a file that is not taken; `nil` for one that is.
    public var asksTooMuch: String? {
        let sectors = definition.sectors
        let count = sectors.mode == .manual ? sectors.lines.count + 1 : sectors.count
        guard count > SectorSpec.counts.upperBound else { return nil }
        return "asks for \(count) sectors, and a lap can have \(SectorSpec.counts.upperBound) at most"
    }

    /// Said with what an import does, where some of the file is not taken.
    public var leftOut: String? {
        hasUnsoundEdges ? "The edges in the file cannot be a circuit's, and are left out." : nil
    }

    /// The same, for the circuit as it is known here: under the first of `keys` that the library files where it files
    /// this. "club course" is "Club Course", whose sessions carry that name.
    public func filed(as keys: [String]) -> ReceivedDefinition {
        guard let key = keys.first(where: { CircuitDefinitionFile.isSame($0, definition.id) }) else { return self }
        var result = self
        result.definition.configuration = CircuitKey.configuration(of: key)
        return result
    }
}

/// What a question about a circuit is of, for its buttons.
public enum CircuitQuestionKind: Sendable, Equatable {
    case change
    /// For another circuit than the one chosen.
    case elsewhere
    /// Takes something of the driver's away, with nothing in its place.
    case removal

    public var isDestructive: Bool { self == .removal }
    /// Asked whether or not it reaches a session. A change is only where it does.
    public var isAlwaysAsked: Bool { self != .change }
    /// Return is Cancel, so that it takes more than a key to answer.
    public var returnCancels: Bool { self != .change }
}

/// Whether a file with a circuit's definition is for the circuit it was asked for on (#934).
public enum CircuitDefinitionFile: Sendable, Equatable {
    case here
    /// For another circuit the app knows, or another of its configurations: said, and asked about first.
    case elsewhere(title: String)
    /// For a place the app does not know, for which the Logbook keeps no line.
    case unknown(name: String)

    /// `key` is the circuit's, of the configuration that is chosen, and `circuit` names one by its id.
    public init(_ file: TrackDefinition, askedAt key: String, circuit: (String) -> String?) {
        guard let id = file.circuitID, let name = circuit(id) else {
            self = .unknown(name: file.title)
            return
        }
        self =
            Self.isSame(file.id, key)
            ? .here : .elsewhere(title: CircuitKey.title(name, configuration: file.configuration))
    }

    /// Whether the library keeps the two under one name, whatever their case, accents and punctuation.
    static func isSame(_ one: String, _ other: String) -> Bool {
        TrackDefinition.slug(one) == TrackDefinition.slug(other)
    }
}

/// What a circuit's card offers to do with the line and the sectors kept there: go back to the ones that came with the
/// app, or where it came with none, have none (#934).
public enum CircuitDefinitionReset: Sendable, Equatable {
    case builtIn
    case remove

    public init(shipped: TrackDefinition?) { self = shipped?.startFinish == nil ? .remove : .builtIn }

    /// Its name on the card, and what its step is called in Edit ▸ Undo.
    public var title: String {
        switch self {
        case .builtIn: "Use the Built-In Line and Sectors"
        case .remove: "Remove Start/Finish and Sectors"
        }
    }

    public var kind: CircuitQuestionKind { self == .remove ? .removal : .change }

    public func question(at place: String) -> String {
        switch self {
        case .builtIn: "Use the built-in line and sectors at \(place)?"
        case .remove: "Remove the start/finish and sectors of \(place)?"
        }
    }

    /// The button that does it, where it is asked about.
    public var answer: String { self == .builtIn ? "Use Built-In" : "Remove" }

    /// What it does to the circuit, before what it does to the sessions. `sectors` are those there will be;
    /// `goesByUsualLayout` where the line is one configuration's own and the usual layout's is there to go by.
    public func words(sectors: SectorSpec, goesByUsualLayout: Bool = false) -> String {
        let split = Self.sentence(sectors)
        switch self {
        case .builtIn: return "The line that came with the app takes the place of yours. \(split)"
        case .remove where goesByUsualLayout: return "This configuration goes by the usual layout's line then. \(split)"
        case .remove: return "Sessions the line timed keep their laps, and new ones are not timed by it. \(split)"
        }
    }

    /// How a lap will be split. Of gates only how many there are, as in `SectorSpec.words`.
    private static func sentence(_ sectors: SectorSpec) -> String {
        switch sectors.mode {
        case .equalDistance where sectors.count > 1: "A lap will have \(sectors.count) sectors of equal length."
        case .cornerAware where sectors.count > 1:
            "A lap will have \(sectors.count) sectors, divided on the straights."
        case .manual where sectors.lines.count == 1: "A lap will be divided by a gate."
        case .manual where !sectors.lines.isEmpty: "A lap will be divided by \(sectors.lines.count) gates."
        case .equalDistance, .cornerAware, .manual: "A lap will have no sectors."
        }
    }
}
