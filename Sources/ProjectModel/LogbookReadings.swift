import Foundation

/// The mapping each session of the Logbook was last known to be read with (#931), and so which sessions
/// a change of mapping reaches. Worked out from the mappings before and after, for every session, and
/// not from what happens to be held in memory: two cars compared, or a circuit's edges measured, come
/// from sessions that were read and not kept.
public struct LogbookReadings: Sendable, Equatable {
    private var keys: [UUID: String] = [:]

    public init() {}

    /// The sessions it knows of. One removed stays known: Undo may bring it back.
    public var sessions: Set<UUID> { Set(keys.keys) }

    /// Knows of `entry`, about to be read, when it does not yet: before the Logbook has been read, a
    /// video's window reads single sessions of it.
    public mutating func note(_ entry: LogbookEntry, mappings: LogbookMappings) {
        if keys[entry.id] == nil { keys[entry.id] = mappings.inForce(for: entry).readingKey }
    }

    /// Those of `entries` with another mapping in force for them than when last asked: what was read of
    /// them, and whatever was made from that, is to be made again. A session not known before is not one.
    public mutating func reached(in entries: [LogbookEntry], by mappings: LogbookMappings) -> Set<UUID> {
        let now = mappings.readingKeys(of: entries)
        let reached = now.filter { id, key in keys[id].map { $0 != key } ?? false }
        keys.merge(now) { _, new in new }
        return Set(reached.keys)
    }
}

/// Things made from sessions that were read, each kept with the sessions it is from, so that another
/// mapping for one takes away exactly what came from it (#931).
public struct MadeFromSessions<Key: Equatable, Made> {
    private struct Kept {
        let key: Key
        let value: Made
        let sessions: Set<UUID>
    }
    private var made: [Kept] = []

    public init() {}

    public subscript(_ key: Key) -> Made? { made.first { $0.key == key }?.value }

    public mutating func keep(_ value: Made, for key: Key, from sessions: Set<UUID>) {
        made.removeAll { $0.key == key }
        made.append(Kept(key: key, value: value, sessions: sessions))
    }

    /// Forgets everything else: for something large, of which the last one asked for is kept.
    public mutating func keepOnly(_ value: Made, for key: Key, from sessions: Set<UUID>) {
        made = [Kept(key: key, value: value, sessions: sessions)]
    }

    public mutating func forget(from sessions: Set<UUID>) {
        made.removeAll { !$0.sessions.isDisjoint(with: sessions) }
    }
}

/// The figures that belong to a session's laps, still from another mapping than the rest (#931): the
/// laps' sectors and speeds, the optimal and rolling laps, the grip and the corners. Its file has no laps
/// of its own, and was not timed as the entry's laps are when it was read with the mapping now in force.
public struct LapFiguresBehind: Codable, Hashable, Sendable {
    /// The mapping they were read with, by its `readingKey`; empty for none.
    public var mappingKey: String
    /// The line its laps were looked for with, its configuration's or, without one, the circuit's; `nil`
    /// for none. With another they may be found.
    public var line: LapLineSpec?
    /// The circuit's line, looked for with after its configuration's (#981).
    public var circuitLine: LapLineSpec?

    public init(mappingKey: String, lines: LapLines = LapLines()) {
        self.mappingKey = mappingKey
        self.lines = lines
    }

    public var lines: LapLines {
        get { LapLines(own: line, circuit: circuitLine) }
        set { (line, circuitLine) = (newValue.own, newValue.circuit) }
    }
}

/// The start/finish lines a session's laps may have been timed by (#981).
public struct LapLines: Hashable, Sendable {
    /// The line of its configuration, or of its circuit when it has none.
    public var own: LapLineSpec?
    /// For a session of a configuration, its circuit's.
    public var circuit: LapLineSpec?

    public init(own: LapLineSpec? = nil, circuit: LapLineSpec? = nil) {
        self.own = own
        self.circuit = circuit
    }

    /// Those there are, the first to try first, none twice.
    public var inOrder: [LapLineSpec] {
        [own, circuit == own ? nil : circuit].compactMap(\.self)
    }
}
