import Foundation
import ProjectModel
import TelemetryKit

/// What the laps of a session are in the Logbook, and which of them is its best: with another of these, a lap of the
/// session is another lap (#934).
public struct ListedLaps: Hashable, Sendable {
    var runLines: RunLines?
    var timing: SessionTiming?
    /// The lines its laps are found by, for a session whose timing is not noted.
    var lines: LapLines?
    var laps: [Double?]
    var best: Int?
    var marks: [LapMark]
    /// The circuit's turns, by which the lap's corners are named.
    var turns: String?

    /// `definition` gives what the track library has under a circuit's key.
    public init(_ entry: LogbookEntry, definition: (String) -> TrackDefinition?) {
        (runLines, timing) = (entry.runLines, entry.lapTiming)
        laps = entry.laps.map(\.seconds)
        (best, marks) = (entry.bestLapNumber, entry.lapMarks)
        guard entry.circuitID != nil else { return }
        if timing == nil { lines = LogbookReferences.lapLines(for: [entry]) { definition($0)?.startFinish }[entry.id] }
        turns = definition(LogbookFilter.circuitKey(of: entry))?.turnsKey
    }
}

/// Which session of the Logbook a lap drawn in a video was read from, through which attribute mapping (#933), worked on
/// how (#935) and as timed by what (#934). Kept beside the lap, so a compile knows when the one it has is no longer the one
/// it would read: both are the Logbook's, and nothing in the video changes with them.
///
/// Only a data input that follows the Logbook, in its mapping, its processing or its laps, has one. A lap set against any other
/// is read with no mapping and as the file counts it, as every video drew it before schema 20, and `nil`
/// stands for that.
struct LogbookLapReading: Hashable, Sendable {
    var entryID: UUID
    /// The chain in force for the session, its own car's included, which need not be the video's. `nil` for an
    /// input with a mapping of its own: that is not for another session's file, so it is read with none.
    var following: AttributeMappingTable?
    /// How the session's data is worked on in the Logbook, for an input that follows that for its own session, so that
    /// the two laps are alike. `nil` for one with settings of its own: they are for its own file.
    var processing: DataProcessing?
    /// `nil` for an input whose laps are its own: the lap is one of those the file has.
    var listed: ListedLaps?

    /// All that the session is read with: its own file alone, as every video has drawn it, whatever loggers are lined
    /// up with it since (#936).
    var reading: SessionReading {
        SessionReading(
            mapping: following ?? AttributeMappingTable(), processing: processing ?? DataProcessing(), loggers: [])
    }

    init?(
        of entry: LogbookEntry, for input: Input, in logbook: Logbook, allSessions: AttributeMappingTable,
        tracks: TrackLibrary? = ProjectCompiler.effectiveTrackLibrary
    ) {
        guard let settings = input.dataSettings else { return nil }
        let followsMapping = settings.logbookMapping != nil
        guard settings.readsOtherSessionsAsTheLogbook else { return nil }
        entryID = entry.id
        if followsMapping || settings.followsLogbookProcessing {
            let mappings = logbook.mappings(allSessions: allSessions)
            if followsMapping { following = mappings.inForce(for: entry) }
            if settings.followsLogbookProcessing { processing = mappings.processing(for: entry) }
        }
        if settings.followsLogbookLaps {
            listed = ListedLaps(entry) { key in tracks?.definition(id: key) }
        }
    }

    /// The same when both read the same lap out of the file, whatever unit it is shown in.
    static func == (one: LogbookLapReading, other: LogbookLapReading) -> Bool {
        one.entryID == other.entryID && one.reading.key == other.reading.key
            && one.listed == other.listed
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(entryID)
        hasher.combine(reading.key)
        hasher.combine(listed)
    }
}

extension DataInputSettings {
    /// Whether what a video draws of another session, against this file, is read as the Logbook has it in any part.
    var readsOtherSessionsAsTheLogbook: Bool {
        logbookMapping != nil || followsLogbookLaps || followsLogbookProcessing
    }
}

/// A lap of a Logbook session as a video is read against it.
struct LogbookLap {
    /// `nil` for a session without a lap to take.
    var lap: Lap?
    /// `nil` where the mapping it was read with gives no distance to draw the lap by: another may.
    var profile: LapProfile?

    /// Lap `number` of the entry's session, or its best lap: of the laps the Logbook lists for an input that
    /// follows those (#994), so of one the circuit's line times too, and else of the laps its file has, as every
    /// video drew it before. `nil` for a session that has none, and one whose file cannot be read.
    ///
    /// `isPersonalBest`: a video that has its own laps draws no other than the best, should that not be whole.
    init?(
        _ number: Int?, of entry: LogbookEntry, for input: Input, as reading: LogbookLapReading?,
        isPersonalBest: Bool = false
    ) {
        guard var session = Self.session(of: entry, for: input, as: reading), !session.laps.isEmpty else { return nil }
        if reading?.listed != nil {
            session.lapMarks = entry.lapMarks
            let wanted = number ?? entry.bestLapNumber
            lap = session.laps.first { $0.number == wanted && $0.isComplete } ?? LapDeltas.sessionBest(in: session)
        } else {
            lap =
                isPersonalBest
                ? LogbookReferences.bestLapForVideo(of: entry, in: session)
                : LogbookReferences.lapForVideo(number, of: entry, in: session)
        }
        profile = lap.flatMap { LapProfile(lap: $0, in: session) }
    }

    /// The entry's file with the laps a video numbers: those the Logbook lists for an input that follows those.
    private static func session(
        of entry: LogbookEntry, for input: Input, as reading: LogbookLapReading?
    ) -> TelemetrySession? {
        let numbered = input.dataSettings?.legacyNumberedChannels ?? false
        let read = reading?.reading ?? .asInTheFile
        guard reading?.listed != nil else {
            return LogbookReferences.loadForVideo(entry, as: read, numberedChannels: numbered)
        }
        return LogbookReferences.loadTimed(
            entry, as: read, tracks: ProjectCompiler.effectiveTrackLibrary, numberedChannels: numbered
        )?.session
    }

    /// Which laps of the entry as `other` numbers them those are that `input` does; `nil` where its file cannot be read.
    static func carry(
        of entry: LogbookEntry, for input: Input, as reading: LogbookLapReading?, to other: Input,
        as otherReading: LogbookLapReading?
    ) -> LapCarry? {
        guard let was = session(of: entry, for: input, as: reading),
            let now = session(of: entry, for: other, as: otherReading)
        else { return nil }
        return LapCarry(from: was, to: now)
    }
}

extension ProjectCompiler.LoadedProject {
    /// The sessions of the Logbook this video draws a lap of through their attribute mapping, or worked on as they
    /// are there, each with the key of what it was read with (`SessionReading.key`).
    public var logbookLapKeys: [UUID: String] {
        let readings = Array(coachingReadings.values) + Array(personalBestReadings.values)
        let keys = readings.compactMap { reading in
            reading.following == nil && reading.processing == nil ? nil : (reading.entryID, reading.reading.key)
        }
        return Dictionary(keys) { first, _ in first }
    }

    /// Whether another reading is in force for one of those now: the video is then to be compiled again, which reads
    /// the lap again (#933, #935). `inForce` gives the Logbook's for a session, and `nil` for one it does not have.
    public func hasLapsToReadAnew(_ inForce: (UUID) -> SessionReading?) -> Bool {
        (Array(coachingReadings.values) + Array(personalBestReadings.values)).contains { read in
            guard let now = inForce(read.entryID) else { return false }
            var again = read
            if read.following != nil { again.following = now.mapping }
            if read.processing != nil { again.processing = now.processing }
            return again.reading.key != read.reading.key
        }
    }

    /// The sessions of the Logbook this video draws a lap of as they list it, each with the laps it had. When it has
    /// others the video is to be compiled again, which reads the lap again (#934).
    public var logbookListedLaps: [UUID: ListedLaps] {
        let readings = Array(coachingReadings.values) + Array(personalBestReadings.values)
        return Dictionary(readings.compactMap { reading in reading.listed.map { (reading.entryID, $0) } }) { first, _ in
            first
        }
    }

    /// The sessions a lap set against `id` is drawn from, which would be read another way if that file followed
    /// the Logbook's mapping: it is read with none now. `inForce` gives the mappings a session might have then.
    ///
    /// Not a session whose laps are its circuit's line's (#981), unless that file follows the Logbook's laps
    /// (#934): no other finds them, with any mapping.
    public func lapsReadAnew(ifFollows id: InputID, inForce: (UUID) -> [AttributeMappingTable]) -> Set<UUID> {
        guard let settings = project.input(id)?.dataSettings, settings.logbookMapping == nil else { return [] }
        let reference = coaching[id] == nil ? nil : coachingHolders[id]
        let sessions = Set([personalBestHolders[id], reference].compactMap(\.self))
        let none = AttributeMappingTable().readingKey
        return sessions.filter { inForce($0).contains { $0.readingKey != none } }
    }
}
