import Foundation
import TelemetryKit

/// What each session of the Logbook was last known to be read with (#931, `SessionReading`) and what timed its laps
/// (#934), and so which sessions a change of either reaches. Worked out from the mappings before and after,
/// for every session, and not from what happens to be held in memory: two cars compared, or a circuit's
/// edges measured, come from sessions that were read and not kept.
public struct LogbookReadings: Sendable, Equatable {
    private struct Reading: Sendable, Equatable {
        var key: String
        var laps: LogbookEntry.LapsRead
    }

    private var keys: [UUID: Reading] = [:]

    public init() {}

    /// The sessions it knows of. One removed stays known: Undo may bring it back.
    public var sessions: Set<UUID> { Set(keys.keys) }

    /// Knows of `entry`, about to be read, when it does not yet: before the Logbook has been read, a
    /// video's window reads single sessions of it.
    public mutating func note(_ entry: LogbookEntry, mappings: LogbookMappings) {
        guard keys[entry.id] == nil else { return }
        keys[entry.id] = Reading(key: mappings.reading(for: entry).key, laps: .init(entry))
    }

    /// Those of `entries` with another reading in force for them than when last asked, or timed another way:
    /// what was read of them, and whatever was made from that, is to be made again. A session not known before
    /// is not one, nor one that was only noted to be timed as it was (`LogbookEntry.isTimed(as:)`).
    public mutating func reached(in entries: [LogbookEntry], by mappings: LogbookMappings) -> Set<UUID> {
        let now = mappings.readingKeys(of: entries)
        var reached: Set<UUID> = []
        for entry in entries {
            guard let key = now[entry.id] else { continue }
            if let known = keys[entry.id], known.key != key || !entry.isTimed(as: known.laps) {
                reached.insert(entry.id)
            }
            keys[entry.id] = Reading(key: key, laps: .init(entry))
        }
        return reached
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
    /// What they were read with, by its `SessionReading.figuresKey`; empty for the file as it is.
    public var mappingKey: String
    /// A line its laps were looked for with, its configuration's or, without one, the circuit's; `nil` for
    /// none. With another they may be found.
    public var line: LapLineSpec?
    /// For a session of a configuration, its circuit's line, which is tried before that one (#981).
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
public struct LapLines: Hashable, Codable, Sendable {
    /// The line of its configuration, or of its circuit when it has none.
    public var own: LapLineSpec?
    /// For a session of a configuration, its circuit's: the one that times a file as it is added.
    public var circuit: LapLineSpec?

    public init(own: LapLineSpec? = nil, circuit: LapLineSpec? = nil) {
        self.own = own
        self.circuit = circuit
    }

    /// Those there are, none twice, the first to try first: the circuit's, which timed the laps when the
    /// file was added. Two lines a step apart can both time them alike, and only the one that did gives
    /// the corners and sectors they came with.
    public var inOrder: [LapLineSpec] {
        [circuit, own == circuit ? nil : own].compactMap(\.self)
    }
}

/// The lines each session's laps were last looked for with and not found (#981), so that what was given
/// up is taken up again once there is another line, and not before.
public struct LapLinesTried: Sendable, Equatable {
    private var lines: [UUID: LapLines] = [:]

    public init() {}

    /// The laps of session `id` were not found with `tried`; `nil` when they were.
    public mutating func note(_ tried: LapLines?, for id: UUID) { lines[id] = tried }

    /// The lines the laps of session `id` were not found with; `nil` for one that has its laps.
    public subscript(id: UUID) -> LapLines? { lines[id] }

    /// The sessions whose laps were not found.
    public var sessions: Set<UUID> { Set(lines.keys) }

    /// The sessions with other lines `now` than those tried, or that are not there any more. They are then no
    /// longer known here: they are about to be tried again.
    public mutating func takeChanged(now: [UUID: LapLines]) -> Set<UUID> {
        let changed = Set(lines.filter { $0.value != now[$0.key] }.keys)
        for id in changed { lines[id] = nil }
        return changed
    }
}

/// Why there are no laps of a session to show or to work figures out from (#981).
public enum LapsUnavailable: Sendable, Equatable {
    /// Its file is not where the Logbook has it, or could not be read.
    case fileNotRead
    /// Its file was read, and no line kept for its circuit times the laps the Logbook has.
    case notTimed
    /// Its file was read, and the line that is noted to have timed it (#934) gives no laps now.
    case notTimedByItsLine

    /// `nil` when `session`, what came of reading the entry's file, has its laps.
    public init?(_ entry: LogbookEntry, readAs session: TelemetrySession?) {
        guard let session else {
            self = .fileNotRead
            return
        }
        guard entry.listsLaps(missingFrom: session) else { return nil }
        self = entry.lapTiming?.line == nil ? .notTimed : .notTimedByItsLine
    }

    public var words: String {
        switch self {
        case .fileNotRead:
            "The session's file could not be read. It may have moved: Show in Finder in the Logbook says where it was."
        case .notTimed:
            "The file has no laps of its own, and the start/finish line saved for the circuit now does not time the "
                + "laps the Logbook has for it. The Logbook keeps their times and figures. Start/Finish and "
                + "Sectors… in the Session menu times it by a line."
        case .notTimedByItsLine:
            "The start/finish line this session was timed by gives no laps with its positions read as they are now. "
                + "Map Attributes… in the Session menu says which columns they are read from. The Logbook keeps the "
                + "laps' times and figures."
        }
    }
}
