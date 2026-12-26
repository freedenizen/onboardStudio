import Foundation
import TelemetryKit
import Testing

@testable import Importers

enum RCZDescribedLapKeys: String, CodingKey {
    case number, startTimestamp, finishTimestamp, isInvalid
}

/// What an archive's own `session.json` says of the session, for checking a reading against.
struct RCZDescribedSession: Decodable {
    struct Lap: Decodable {
        var number: Int
        var startTimestamp: Int64
        var finishTimestamp: Int64?
        /// What RaceChrono marks a lap it does not count: one cut short, or one the driver ruled out.
        var isInvalid: Bool

        /// Seconds, for a lap that was finished.
        var duration: Double? { finishTimestamp.map { Double($0 - startTimestamp) / 1000 } }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: RCZDescribedLapKeys.self)
            number = try container.decode(Int.self, forKey: .number)
            startTimestamp = try container.decode(Int64.self, forKey: .startTimestamp)
            finishTimestamp = try container.decodeIfPresent(Int64.self, forKey: .finishTimestamp)
            isInvalid = try container.decodeIfPresent(Bool.self, forKey: .isInvalid) ?? false
        }
    }

    var bestLaptime: Int?
    var lengthDistance: Int?
    var laps: [Lap]

    /// How many recordings the archive holds, and what its `session.json` says.
    static func read(_ url: URL) throws -> (described: RCZDescribedSession, recordings: Int) {
        let archive = try ZipArchive(contentsOf: url)
        let data = try #require(try archive.contents(of: "session.json"))
        let folders = Set(archive.entries.compactMap { RCZImporter.Name($0.name)?.recording })
        return (try JSONDecoder().decode(RCZDescribedSession.self, from: data), folders.count)
    }
}

/// What must hold of any archive of a resumed session, whatever is in it: the reading agrees with
/// what the file says of itself. Run on the fixture here, and on real archives by
/// `RCZResumedReferenceTests`.
enum RCZResumedChecks {
    static func check(_ url: URL) throws {
        let (described, recordings) = try RCZDescribedSession.read(url)
        let table = try RCZImporter().importFile(at: url)
        let session = try RCZImporter().importSession(at: url)
        let name = url.lastPathComponent

        #expect(table.recordings.count == recordings, "\(name): every recording is read")
        #expect(table.times == table.times.sorted() && Set(table.times).count == table.times.count)
        for (earlier, later) in zip(table.recordings, table.recordings.dropFirst()) {
            #expect(earlier.upperBound < later.lowerBound, "\(name): one recording ends before the next begins")
        }

        // The distance of the day is the sum of the recordings', as the file's own total is.
        let distance = try #require(session[.distance], "\(name) has no distance")
        #expect(zip(distance.values, distance.values.dropFirst()).allSatisfy { $0 <= $1 }, "\(name): never backwards")
        if let total = described.lengthDistance {
            #expect(abs(try #require(distance.maxValue) - Double(total) / 1000) < 0.01, "\(name): lengthDistance")
        }

        // A lap the file timed is a whole lap of that time, and one it did not finish is not.
        var quickest: (lap: RCZDescribedSession.Lap, seconds: Double)?
        for lap in described.laps {
            let read = session.laps.first { $0.number == lap.number }
            guard let seconds = lap.duration else {
                #expect(read?.isComplete != true, "\(name): lap \(lap.number) was never finished")
                continue
            }
            let whole = try #require(read, "\(name): lap \(lap.number) is not listed")
            #expect(whole.isComplete, "\(name): lap \(lap.number) was timed, and is listed as partial")
            #expect(abs((whole.duration ?? 0) - seconds) < 0.001, "\(name): lap \(lap.number)")
            if seconds < quickest?.seconds ?? .infinity { quickest = (lap, seconds) }
        }
        #expect(session.laps.filter(\.isComplete).count == described.laps.filter { $0.duration != nil }.count)
        // No lap runs from one recording into the next (to a millisecond: a lap's times and a
        // recording's are worked out from the logger's in two ways).
        for lap in session.laps {
            let end = try #require(lap.end)
            let within = table.recordings.contains {
                $0.lowerBound - 0.001 <= lap.start && end <= $0.upperBound + 0.001
            }
            #expect(within, "\(name): lap \(lap.number) is not within one recording")
        }

        // The best lap of the day is the file's, unless the file's quickest is one it calls invalid.
        let best = try #require(SessionStats(session: session).bestLap, "\(name) has no best lap")
        let fastest = try #require(quickest)
        #expect(best.number == fastest.lap.number)
        if !fastest.lap.isInvalid, let bestLaptime = described.bestLaptime {
            #expect(abs(best.seconds - Double(bestLaptime) / 1000) < 0.001, "\(name): bestLaptime")
        }

        // Timed from a line instead, the laps are still the file's: none runs across a stop.
        let first = try #require(session.laps.first { $0.isComplete })
        var options = SessionBuilder.Options()
        options.finishLine = try #require(LapDetector.finishLine(at: first.start, in: session))
        let timed = try RCZImporter().importSession(at: url, options: options)
        let longest = try #require(described.laps.compactMap(\.duration).max())
        for lap in timed.laps where lap.isComplete {
            #expect((lap.duration ?? 0) < longest + 1, "\(name): lap \(lap.number) from the line runs across a stop")
        }
        let bestFromLine = try #require(SessionStats(session: timed).bestLap)
        #expect(abs(bestFromLine.seconds - fastest.seconds) < 0.2, "\(name): the best lap, timed from the line")
    }
}

/// #1002 as it was reported: a whole track day in one session, stopped after each outing and
/// resumed for the next, of which the Logbook listed "8 complete of 28" with the first outing's
/// best lap as the day's.
///
/// `.archives/resumed-day.rcz` is laid out as that archive was (`Scripts/make-rcz-fixtures.py`):
/// five recordings, the third a few seconds in the paddock with the car's reader listed and
/// silent; 32 laps in `session.json`, four of them the lap each outing was stopped in; the
/// quickest lap of the day in the last outing.
@Suite("A whole track day in one resumed session (#1002)")
struct RCZResumedDayTests {
    static let fixture = ".archives/resumed-day.rcz"
    /// The laps the four outings were stopped in.
    static let cutShort = [9, 18, 25, 32]

    func session(_ options: SessionBuilder.Options = .init()) throws -> TelemetrySession {
        try RCZImporter().importSession(at: try Fixtures.url(Self.fixture), options: options)
    }

    @Test func theReadingAgreesWithWhatTheFileSaysOfItself() throws {
        try RCZResumedChecks.check(try Fixtures.url(Self.fixture))
    }

    @Test func everyOutingIsRead() throws {
        let table = try RCZImporter().importFile(at: try Fixtures.url(Self.fixture))
        #expect(table.recordings.count == 5)
        let begins = [0, 1_611.2, 4_407, 4_438.6, 6_614.4]
        #expect(zip(table.recordings.map(\.lowerBound), begins).allSatisfy { abs($0 - $1) < 1e-6 })
        // The GPS's samples of the five, and one more from the accelerometer at the end of each.
        #expect(table.times.count == 1_112 + 958 + 116 + 758 + 749 + 5)
        #expect(table.lapMarkers.count == 31, "the last outing's unfinished lap is the builder's to close")
    }

    @Test func twentyEightLapsOfThirtyTwoAreWholeLaps() throws {
        let laps = try session().laps
        #expect(laps.map(\.number) == Array(1...32))
        #expect(laps.filter { !$0.isComplete }.map(\.number) == Self.cutShort)
        #expect(laps.filter(\.isComplete).count == 28)
    }

    /// The quickest lap of the first outing was shown as the day's, because the quicker laps of
    /// the afternoon had nothing recorded under them.
    @Test func theBestLapOfTheDayIsInTheLastOuting() throws {
        let best = try #require(SessionStats(session: try session()).bestLap)
        #expect(best.number == 30 && abs(best.seconds - 9.75) < 1e-6)
        let table = try RCZImporter().importFile(at: try Fixtures.url(Self.fixture))
        let lastOuting = try #require(table.recordings.last)
        let finished = try #require(try session().laps.first { $0.number == 30 }?.end)
        #expect(lastOuting.contains(finished))
    }

    /// A lap that was finished and that RaceChrono marks invalid is a whole lap here, as it is in
    /// an archive recorded in one go; the lap a stop cut short is marked invalid too, and is not.
    @Test func aFinishedLapMarkedInvalidIsStillAWholeLap() throws {
        let described = try RCZDescribedSession.read(try Fixtures.url(Self.fixture)).described
        let invalid = described.laps.filter(\.isInvalid).map(\.number)
        #expect(invalid == [7, 9, 18, 25, 31, 32])
        let laps = try session().laps
        #expect(laps.filter { [7, 31].contains($0.number) }.map(\.isComplete) == [true, true])
    }

    /// The third recording is 11.5 s in the paddock. Its folder lists the car's reader, which
    /// wrote nothing in it, and has the accelerometer's and the gyro's copies of the distance,
    /// which the other recordings do not.
    @Test func theRecordingInThePaddockIsReadForWhatItHas() throws {
        let table = try RCZImporter().importFile(at: try Fixtures.url(Self.fixture))
        #expect(
            table.columns.map(\.name) == [
                "latitude", "longitude", "distance", "speed", "altitude", "bearing", "device_battery_level",
                "satellites", "fix_type", "accuracy", "x_acc", "y_acc", "z_acc", "x_rate_of_rotation",
                "y_rate_of_rotation", "z_rate_of_rotation", "speed", "rpm_rear", "obd_99317", "obd_132085",
                "obd_1049613",
            ])
        let paddock = table.recordings[2]
        let session = try session()
        #expect(try #require(session[.speed]).times.filter(paddock.contains).count == 116)
        #expect(try #require(session[.aux("x_acc")]).times.filter(paddock.contains).count == 117)
        let reader = try #require(table.columns.first { $0.name == "rpm_rear" })
        let logged = zip(table.times, reader.values).filter { $0.1 != nil }.map(\.0)
        #expect(!logged.isEmpty && !logged.contains(where: paddock.contains))
        // 2.875 m in the paddock, carried on from the two outings before it.
        let distance = try #require(session[.distance])
        let there = zip(distance.times, distance.values).filter { paddock.contains($0.0) }.map(\.1)
        #expect(abs(try #require(there.first) - 5_302.9) < 1e-6)
        #expect(abs(try #require(there.last) - 5_305.775) < 1e-6)
    }

    /// With a start/finish line set, the laps are timed from the positions and not read from the
    /// file's list. A lap ran from each stop to the first crossing of the next outing: the longest
    /// of the day by far, so the only whole lap, and the best.
    @Test func timedFromALineTheLapsAreTheSameLaps() throws {
        var options = SessionBuilder.Options()
        options.finishLine = FinishLine(latitude: 38.161025, longitude: -122.454, headingDegrees: 90)
        let timed = try session(options).laps
        let listed = try session().laps
        #expect(timed.map(\.number) == Array(0...32), "and the out-lap of the first outing")
        #expect(timed.filter { !$0.isComplete }.map(\.number) == [0] + Self.cutShort)
        for (line, file) in zip(timed.dropFirst(), listed) {
            // To a sample of the GPS: the line is crossed between two of them.
            #expect(abs(line.start - file.start) < 0.1 && abs((line.end ?? 0) - (file.end ?? 0)) < 0.1)
        }
        let best = try #require(SessionStats(session: try session(options)).bestLap)
        #expect(best.number == 30 && abs(best.seconds - 9.75) < 0.05)
    }

    // MARK: - A project saved by an earlier build

    /// What was reported: 28 laps listed, the first outing's eight whole, every later one with
    /// nothing under it, and lap 4 the best. A project saved then keeps exactly that.
    @Test func aProjectSavedBeforeListsEightWholeLapsOfTwentyEight() throws {
        var options = SessionBuilder.Options()
        options.legacyFirstRecordingOnly = true
        let session = try session(options)
        #expect(session.laps.count == 28)
        #expect(session.laps.filter(\.isComplete).map(\.number) == Array(1...8))
        #expect(!session.laps.contains { Self.cutShort.contains($0.number) })
        let best = try #require(SessionStats(session: session).bestLap)
        #expect(best.number == 4 && abs(best.seconds - 10.1) < 1e-6)
        #expect(abs(try #require(session.timeRange).upperBound - 111.2) < 1e-6)

        // And with a line set, it is timed over the first outing alone, as it was.
        options.finishLine = FinishLine(latitude: 38.161025, longitude: -122.454, headingDegrees: 90)
        let timed = try self.session(options).laps
        #expect(timed.map(\.number) == Array(0...9))
        #expect(timed.filter(\.isComplete).map(\.number) == Array(1...8))
    }
}

/// The same checks on real archives of resumed sessions, which are never committed: every `.rcz`
/// in `ONBOARD_SAMPLES_DIR`, or in a folder of it, that holds a `resume_<number>/` recording. It
/// skips when the folder is not set or has none. Nothing here is a value read from one of them:
/// each archive is checked against its own `session.json`.
@Suite("Real archives of resumed sessions")
struct RCZResumedReferenceTests {
    static func archives() -> [URL] {
        guard let samples = ProcessInfo.processInfo.environment["ONBOARD_SAMPLES_DIR"] else { return [] }
        let folder = URL(fileURLWithPath: (samples as NSString).expandingTildeInPath)
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects ?? []
        return files.compactMap { $0 as? URL }.filter { url in
            guard url.pathExtension.lowercased() == "rcz", let archive = try? ZipArchive(contentsOf: url) else {
                return false
            }
            return archive.entries.contains { (RCZImporter.Name($0.name)?.recording ?? 0) > 0 }
        }.sorted { $0.path < $1.path }
    }

    @Test func everyResumedArchiveAgreesWithWhatItSaysOfItself() throws {
        for url in Self.archives() {
            try RCZResumedChecks.check(url)
        }
    }
}
