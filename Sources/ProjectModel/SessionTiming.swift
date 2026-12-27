import Foundation
import TelemetryKit

/// What a session's kept laps were timed with (#934): the laps its file gives, its circuit's start/finish
/// line or a line of its own, and how the laps were split into sectors.
///
/// It is a copy and not a reference. The circuit's line can be moved in the track library afterwards, or go
/// with the settings saved there; the laps the entry lists were still timed by this one. Where this and the
/// circuit differ, the session is behind its circuit. The Logbook's own readings of the file go by it, and so
/// does a video's data file that follows the Logbook's laps (`SessionLapSetup`).
///
/// Runs have a start and a finish of their own (`LogbookEntry.runLines`) and no timing of this kind.
public struct SessionTiming: Hashable, Codable, Sendable {
    /// Where the laps come from.
    public enum Source: String, Hashable, Codable, Sendable, CaseIterable {
        /// The laps are the file's own: counted by its logger, or timed by a start gate it recorded, which
        /// comes with the file. No line from anywhere else had a say in them.
        case file
        /// The circuit's line, as the track library had it for `configuration`.
        case circuit
        /// A line the driver placed for this session alone.
        case own

        /// Whose the first line placed for a session is: the circuit's where the app knows the circuit and it has none
        /// yet, else the session's own.
        public static func ofFirstLine(knowsCircuit: Bool, circuitHasLine: Bool) -> Source {
            knowsCircuit && !circuitHasLine ? .circuit : .own
        }
    }

    public private(set) var source: Source
    /// The line that timed the laps; `nil` for the file's own, which its file gives again. Its
    /// `ignoreFirstCrossings` is this session's: how many times a car crossed the line before it was up to
    /// speed says nothing of the circuit.
    public private(set) var line: LapLineSpec?
    /// Whose line it was, of the circuit's configurations; `nil` for the usual layout, and whenever
    /// `source` is not the circuit.
    public private(set) var configuration: String?
    /// How the laps were split into sectors, with only what that goes by (`SectorSpec.cut`), so that two
    /// sessions split alike say the same; `nil` when it is not known.
    public var sectors: SectorSpec? {
        didSet {
            sectors = sectors?.cut
            hasFileSectors = false
        }
    }
    /// The sectors are those of the gates its file recorded, and not its circuit's, which had none chosen when the
    /// file was added: the session keeps them until the driver chooses the circuit's.
    public private(set) var hasFileSectors = false

    private init(source: Source, line: LapLineSpec?, configuration: String?, sectors: SectorSpec?) {
        self.source = source
        self.line = line
        self.configuration = configuration.map(CircuitKey.cleaned).flatMap { $0.isEmpty ? nil : $0 }
        self.sectors = sectors?.cut
    }

    /// The file's own laps.
    public static func file(sectors: SectorSpec? = nil) -> SessionTiming {
        SessionTiming(source: .file, line: nil, configuration: nil, sectors: sectors)
    }

    /// Laps timed by the circuit's line, as it is now for `configuration`.
    public static func circuit(
        _ line: LapLineSpec, configuration: String? = nil, sectors: SectorSpec? = nil
    ) -> SessionTiming {
        SessionTiming(source: .circuit, line: line, configuration: configuration, sectors: sectors)
    }

    /// Laps timed by a line that is this session's alone.
    public static func own(_ line: LapLineSpec, sectors: SectorSpec? = nil) -> SessionTiming {
        SessionTiming(source: .own, line: line, configuration: nil, sectors: sectors)
    }

    /// This, split by `gates`, which its file recorded.
    public func split(byFileGates gates: SectorSpec) -> SessionTiming {
        var timing = self
        timing.sectors = gates
        timing.hasFileSectors = true
        return timing
    }

    /// This in place of `noted`: sectors that are still those of the file say so.
    public func keepingFileSectors(of noted: SessionTiming?) -> SessionTiming {
        guard let noted, noted.hasFileSectors, let gates = noted.sectors, gates == sectors else { return self }
        return split(byFileGates: gates)
    }

    private enum CodingKeys: String, CodingKey { case source, line, configuration, sectors, sectorsFrom }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(line, forKey: .line)
        try c.encodeIfPresent(configuration, forKey: .configuration)
        try c.encodeIfPresent(sectors, forKey: .sectors)
        // Absent, they are the circuit's, as in every note made before.
        if hasFileSectors { try c.encode(Source.file, forKey: .sectorsFrom) }
    }

    /// Throws for laps timed by a line that is not there: which laps they are could not be said.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sectors = try c.decodeIfPresent(SectorSpec.self, forKey: .sectors)
        switch try c.decode(Source.self, forKey: .source) {
        case .file:
            self = .file(sectors: sectors)
        case .circuit:
            self = .circuit(
                try c.decode(LapLineSpec.self, forKey: .line),
                configuration: try c.decodeIfPresent(String.self, forKey: .configuration), sectors: sectors)
        case .own:
            self = .own(try c.decode(LapLineSpec.self, forKey: .line), sectors: sectors)
        }
        hasFileSectors = sectors != nil && (try? c.decode(Source.self, forKey: .sectorsFrom)) == .file
    }
}

extension TelemetrySession {
    /// Whether the car crossed the line it is timed by. Laps from a line it never crossed are one, lap 0, that
    /// is the whole drive: the line timed nothing.
    public var crossedItsLine: Bool { laps.contains { $0.number > 0 } }
}

extension LogbookEditName {
    /// "Change Start/Finish", "Change Sectors" or both: a line or gates placed for a circuit or a session (#934).
    public static func changingTiming(line: Bool, sectors: Bool) -> String {
        switch (line, sectors) {
        case (true, true): "Change Start/Finish and Sectors"
        case (false, true): "Change Sectors"
        default: "Change Start/Finish"
        }
    }

    /// What such a change is called once it was taken back from the bar, and Edit ▸ Undo makes it again.
    /// A file's turns and edges are named by themselves, and with a line or sectors all of it is.
    public static func puttingBack(line: Bool, sectors: Bool, turns: Bool = false, edges: Bool = false) -> String {
        if turns || edges {
            guard !line, !sectors else { return "Put Back Track Definition" }
            return turns && edges ? "Put Back Turns and Track Edges" : turns ? "Put Back Turns" : "Put Back Track Edges"
        }
        return changingTiming(line: line, sectors: sectors).replacing("Change ", with: "Put Back ", maxReplacements: 1)
    }

    /// What an edit of a session's timing alone is called: for the line or the sectors where one was placed
    /// or moved, and for the timing where the driver chose the file's laps or the circuit's line instead.
    static func timing(_ old: SessionTiming?, _ new: SessionTiming?) -> String {
        guard let new, new.source == .own || new.source == old?.source else { return "Change Lap Timing" }
        // Sectors that were never noted have not been changed by being noted.
        let sectors = old?.sectors != nil && new.sectors != nil && old?.sectors != new.sectors
        let line = old?.source != new.source || old?.line != new.line
        return line || sectors ? changingTiming(line: line, sectors: sectors) : "Change Lap Timing"
    }
}
