import CryptoKit
import Foundation
import TelemetryKit

extension LogbookEntry {
    /// An entry for `session`, read from `url` by `importerID`: the laps and their times, the
    /// best, optimal and fastest rolling lap, the circuit when `circuit` says so, the date from
    /// the file, and a hash and bookmark of the file. `car` and `driver` default to what the file
    /// says about the driver and nothing about the car. `hashed` is the file's `hash(of:)` when the
    /// caller has it already: a long camera recording read as a session was read through twice for
    /// it (#820).
    public static func make(
        session: TelemetrySession, file url: URL, importerID: String, circuitID: String?, car: String = "",
        driver: String? = nil, hashed: (hex: String, byteCount: Int)? = nil
    ) throws -> LogbookEntry {
        let (hash, bytes) = try hashed ?? Self.hash(of: url)
        let bookmark =
            (try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil))
        let source = SourceFile(
            path: url.path, bookmark: bookmark, contentHash: hash, byteCount: bytes, importerID: importerID)
        var entry = LogbookEntry(
            file: source, circuitID: circuitID, trackName: session.info.trackName, date: session.info.createdAt,
            car: car, driver: driver ?? session.info.driverName ?? "",
            durationSeconds: session.duration > 0 ? session.duration : nil)
        // The top speed, the distance and the laps' speeds, read around the stretches its GPS
        // cannot be trusted in (#753).
        entry.readLaps(of: session)
        return entry
    }
}

/// How a logbook entry's laps are read from its file: which reading they are from, whether this
/// build should read them again, the laps the driver leaves out (#554), and each lap's sector
/// times and speeds (#557).
extension LogbookEntry {
    /// The reading the laps of an entry are from. 2 (#477): a RaceChrono file's first lap begins
    /// at the first crossing of the line and is a whole lap — read from an `.rcz` archive it had
    /// swallowed the out-lap, and from a CSV it was called partial.
    public static let lapMeasurement = 2

    /// Whether the Logbook should offer to read this entry's file again (#498): it was read
    /// before the first lap was corrected, and it is one the correction can change — an archive,
    /// or a file whose first lap was called partial. A file it cannot change is not offered:
    /// reading it again would cost the time and move nothing. Laps that begin at lap 0 are not
    /// the file's own count but the app's, from a start/finish line; the correction is not about
    /// them, and read again without that line they would be lost.
    public var needsLapReading: Bool {
        guard lapMeasurement < Self.lapMeasurement, let first = laps.first, first.number != 0 else { return false }
        return file.importerID == "racechrono-rcz" || !first.isComplete
    }

    /// Reads the laps of `session` into the entry with this build's reading, and with them what
    /// is worked out from the laps: the best, the optimal and the fastest rolling lap, and the
    /// corners of the best lap, which may be another lap now. Nothing the driver wrote — the car,
    /// the conditions, the notes — is touched.
    public mutating func readLaps(of session: TelemetrySession) {
        // The laps the driver said do not count (#554) are theirs too, and every figure read here
        // leaves them out.
        var session = session
        session.lapMarks = lapMarks
        let stats = SessionStats(session: session)
        // Cones and an off-course are the driver's (#552): a run keeps them when its file is read again.
        let penalties = Dictionary(laps.map { ($0.number, ($0.cones, $0.offCourse)) }, uniquingKeysWith: { a, _ in a })
        laps = session.laps.listed.map { lap in
            let kept = penalties[lap.number]
            return LapRecord(
                number: lap.number, seconds: lap.duration, isComplete: lap.isComplete, cones: kept?.0 ?? 0,
                offCourse: kept?.1 ?? false, notCounted: session.lapMark(of: lap)?.reason)
        }
        bestLap = stats.bestLap?.seconds
        bestLapNumber = stats.bestLap?.number
        optimalLap = stats.optimalLap
        optimalSources = stats.optimalSources
        fastestRollingLap = CoachingReference.fastestRolling.resolve(in: session)?.duration
        lapMeasurement = Self.lapMeasurement
        applyPenalties()
        // The laps' sectors and speeds, the GPS and the top speed and distance (#753).
        readFigures(of: session)
        readGrip(of: session)
        readCorners(of: session)
        readPerformance(of: session)
        lapFiguresBehind = nil
        keepMappingKey(of: session)
    }

    /// Lap `number` of `session` — this entry's file as the Logbook reads it — left out for
    /// `reason`, or counted again when `reason` is `nil` (#554), and the figures read again
    /// without it: the best, optimal and rolling laps, the best lap's corners. `false` when the
    /// session has no such lap or nothing changed.
    @discardableResult
    public mutating func markLap(_ number: Int, as reason: LapMark.Reason?, in session: TelemetrySession) -> Bool {
        guard let lap = session.laps.first(where: { $0.number == number && $0.isListed }) else { return false }
        guard lapMarks.mark(of: lap)?.reason != reason else { return false }
        lapMarks = lapMarks.marking(lap, as: reason)
        readLaps(of: session)
        return true
    }

    // MARK: - Sectors and speeds (#557)

    /// The reading the laps' sector times and speeds are from. 1 (#557): the first.
    public static let splitsMeasurement = 1

    /// Whether its laps are still to be given their sector times and speeds: it was entered
    /// before they were read. The Logbook reads them from the file when it next shows the session.
    public var needsSplitReading: Bool { splitsMeasurement < Self.splitsMeasurement && !laps.isEmpty }

    /// Puts each lap's sector times and its top and minimum speed on `laps`, from `session`,
    /// matched by lap number. Nothing else on a lap or on the entry changes: not its times, not
    /// its best or optimal lap, not anything the driver wrote.
    ///
    /// A lap the recording began during — the out-lap from the pits — has no sector times: they
    /// are counted from where its lap began, which was not the line, so its first sector would be
    /// any length and could pass for the best.
    public mutating func readSplits(of session: TelemetrySession) {
        let listed = session.laps.listed
        let times = sectorTimes(in: session)
        // Not from the stretches its GPS cannot be trusted in (#753).
        let speeds = SessionStats.speedRanges(of: listed, in: session, leavingOut: session.unsoundStretches)
        for index in laps.indices {
            let number = laps[index].number
            laps[index].sectors = times[index]
            laps[index].topSpeed = speeds[number]?.upperBound
            laps[index].minSpeed = speeds[number]?.lowerBound
        }
        splitsMeasurement = Self.splitsMeasurement
    }

    /// Each of its laps' sector times in `session`, matched by lap number; none for a session without sectors.
    func sectorTimes(in session: TelemetrySession) -> [[Double?]] {
        guard let sectors = session.sectors else { return laps.map { _ in [] } }
        let unseenStarts = Set(
            session.laps.listed.filter { lap in
                !lap.isComplete && session.timeRange.map { lap.start <= $0.lowerBound + 0.5 } ?? false
            }
            .map(\.number))
        return laps.map { lap in
            unseenStarts.contains(lap.number)
                ? Array(repeating: nil, count: sectors.count) : sectors.times(ofLap: lap.number)
        }
    }

    /// How many sectors its laps are timed in; 0 when it has none.
    public var sectorCount: Int { laps.map(\.sectors.count).max() ?? 0 }

    /// The quickest time in each sector by any of its laps that counts, `nil` for a sector none of
    /// them timed: the times its optimal lap is made of.
    public var bestSectors: [Double?] {
        (0..<sectorCount).map { index in
            // Of the laps that count (#554), as the optimal lap is.
            laps.filter(\.counts).compactMap { $0.sectors.indices.contains(index) ? $0.sectors[index] : nil }.min()
        }
    }

    /// How far `lap` was off the session's best lap, in seconds; zero on the best lap itself,
    /// `nil` for a lap that did not finish.
    public func gapToBest(_ lap: LapRecord) -> Double? {
        guard lap.isComplete, let seconds = lap.seconds, let bestLap else { return nil }
        return seconds - bestLap
    }

    /// The highest top speed and the highest minimum speed of its complete laps, m/s: the ones
    /// that stand out in their columns. A higher minimum is the better one, the slowest corner
    /// taken quicker; an out-lap's crawl from the pits is no record.
    public var bestTopSpeed: Double? { laps.filter(\.isComplete).compactMap(\.topSpeed).max() }
    public var bestMinSpeed: Double? { laps.filter(\.isComplete).compactMap(\.minSpeed).max() }

    // MARK: - The file

    /// How to read its file again: with the importer that read it first, and in runs between its
    /// lines when it is timed in runs, so a reference, a personal best or a re-reading of its laps
    /// sees the same laps the logbook lists. For the same reason laps timed by a line are timed by the
    /// one noted with them, wherever the circuit's is now, and split into the sectors noted (#934).
    ///
    /// `reading` is what each attribute is read from, and how the samples are worked on: what is in force for
    /// the session (`LogbookMappings.reading(for:)`), unless the caller wants the file as it is and says so
    /// (`SessionReading.asInTheFile`). It has no default, so no reader leaves the chain out by not knowing of it
    /// (#931). However they are worked on, the laps are timed on the positions as recorded (#935).
    public func readingSettings(_ reading: SessionReading) -> DataInputSettings {
        var settings = DataInputSettings()
        settings.importerID = file.importerID
        settings.lapLine = runLines?.start ?? lapTiming?.line
        settings.runFinishLine = runLines?.finish
        if !isRuns, let sectors = lapTiming?.sectors { settings.sectors = sectors }
        settings.measuresPerformance = measuresPerformance
        settings.attributeMappings = reading.mapping
        settings.takeProcessing(reading.processing)
        settings.positionsAsRecorded = true
        return settings
    }

    /// SHA-256 of the file, streamed, and its length.
    public static func hash(of url: URL) throws -> (hex: String, byteCount: Int) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var total = 0
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
            total += chunk.count
        }
        let digest = hasher.finalize()
        return (digest.map { String(format: "%02x", $0) }.joined(), total)
    }
}
