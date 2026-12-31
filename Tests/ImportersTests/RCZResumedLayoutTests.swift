import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// #1002: the other ways a session comes to be stopped and resumed, each as a small archive made
/// here (`RCZArchiveBuilder`): a day of more than ten outings, a recording deleted from the middle,
/// a device plugged in after lunch, a logger started before it had a fix.
@Suite("The ways a RaceChrono session is stopped and resumed (#1002)")
struct RCZResumedLayoutTests {
    typealias Recording = RCZArchiveBuilder.Recording
    typealias Lap = RCZArchiveBuilder.Lap

    static let start = RCZArchiveBuilder.start
    static let minute: Int64 = 60_000

    /// The table and the session of an archive of these recordings and laps.
    func read(
        _ recordings: [Recording], laps: [Lap] = [], order: [String]? = nil, options: SessionBuilder.Options = .init()
    ) throws -> (table: RawTable, session: TelemetrySession) {
        let url = try RCZArchiveBuilder(recordings: recordings, laps: laps, order: order).write()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return (try RCZImporter().importFile(at: url), try RCZImporter().importSession(at: url, options: options))
    }

    func laps(_ session: TelemetrySession) -> [String] {
        session.laps.map { "\($0.number) \($0.isComplete ? "complete" : "partial")" }
    }

    /// Whether a channel's values never go down from one reading to the next.
    func neverRunsBackwards(_ channel: Channel) -> Bool {
        zip(channel.values, channel.values.dropFirst()).allSatisfy { $0 <= $1 }
    }

    // MARK: - Which folders

    /// An endurance day: the tenth resume is `resume_10`, which a zip lists before `resume_2`. Read
    /// in the order of their names, the distance of the day ran backwards eight times.
    @Test func theTenthResumeComesAfterTheNinth() throws {
        let recordings = (0...11).map { number in
            Recording(
                folder: number == 0 ? "" : "resume_\(number)/", start: Self.start + Int64(number) * Self.minute,
                samples: 5)
        }
        let listed = recordings.map(\.folder).sorted()
        let (tenth, second) = (listed.firstIndex(of: "resume_10/"), listed.firstIndex(of: "resume_2/"))
        #expect(try #require(tenth) < (try #require(second)))
        let (table, session) = try read(recordings, order: listed)
        #expect(table.recordings.count == 12)
        #expect(table.recordings.map(\.lowerBound) == (0...11).map { Double($0) * 60 })
        let distance = try #require(session[.distance])
        #expect(distance.count == 12 * 5)
        #expect(neverRunsBackwards(distance))
        #expect(abs(try #require(distance.maxValue) - 12 * 12) < 1e-6, "12 m in each of the twelve")
    }

    /// A recording deleted in RaceChrono leaves its number unused.
    @Test func aNumberLeftOutIsNoRecordingMissed() throws {
        let recordings = [
            Recording(folder: "", start: Self.start, samples: 5),
            Recording(folder: "resume_2/", start: Self.start + Self.minute, samples: 5),
            Recording(folder: "resume_5/", start: Self.start + 2 * Self.minute, samples: 5),
        ]
        let (table, session) = try read(recordings)
        #expect(table.recordings.map(\.lowerBound) == [0, 60, 120])
        #expect(try #require(session[.speed]).count == 15)
    }

    /// The rows of the table are in order of time, so the recordings are joined in that order
    /// too, whatever their folders are numbered.
    @Test func recordingsAreJoinedInTheOrderTheyWereMade() throws {
        let recordings = [
            Recording(folder: "", start: Self.start, samples: 5),
            Recording(folder: "resume_1/", start: Self.start + 2 * Self.minute, samples: 7),
            Recording(folder: "resume_2/", start: Self.start + Self.minute, samples: 9),
        ]
        let (table, session) = try read(recordings)
        #expect(table.recordings.map(\.lowerBound) == [0, 60, 120])
        let distance = try #require(session[.distance])
        #expect(neverRunsBackwards(distance))
        #expect(abs(try #require(distance.maxValue) - (12 + 24 + 18)) < 1e-6)
        #expect(distance.values[5] == 12, "the recording made second begins where the first ended")
    }

    /// A folder with nothing recorded in it is no recording, and the session is read as one made
    /// in one go: its laps are listed as they always were.
    @Test func aFolderWithNothingRecordedInItIsNoRecording() throws {
        var empty = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 0)
        empty.hasGPS = false
        let laps = [
            Lap(number: 1, start: Self.start + 1_000, finish: Self.start + 3_000),
            Lap(number: 2, start: Self.start + 3_000),
        ]
        let (table, session) = try read([Recording(folder: "", start: Self.start, samples: 50), empty], laps: laps)
        #expect(table.recordings.isEmpty)
        #expect(table.lapMarkers == [RawLapMarker(number: 1, time: 3, start: 1)])
        #expect(self.laps(session) == ["1 complete", "2 partial"])
    }

    /// A later recording's folder may not say what its devices are; they are what the archive's
    /// own description says.
    @Test func aRecordingThatDoesNotDescribeItsDevicesIsReadWithTheArchives() throws {
        var later = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 10, hasEngineSpeed: true)
        later.isDescribed = false
        let first = Recording(folder: "", start: Self.start, samples: 10, hasEngineSpeed: true)
        let (table, session) = try read([first, later])
        #expect(table.columns.map(\.name) == ["latitude", "longitude", "distance", "speed", "x_acc", "rpm"])
        #expect(try #require(session[.rpm]).count == 2 + 2)
    }

    // MARK: - Which devices

    /// The car's reader was plugged in for the second outing: one column, with nothing in the first.
    @Test func aDeviceThatJoinedLaterIsAColumnFromThen() throws {
        let recordings = [
            Recording(folder: "", start: Self.start, samples: 20),
            Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 20, hasEngineSpeed: true),
        ]
        let (table, session) = try read(recordings)
        #expect(table.columns.map(\.name) == ["latitude", "longitude", "distance", "speed", "x_acc", "rpm"])
        #expect(table.columns.last?.source == "200: canbus", "described in its own recording's folder only")
        let rpm = try #require(session[.rpm])
        #expect(rpm.count == 4 && rpm.times.allSatisfy { $0 >= 60 })
    }

    /// And one unplugged after the first outing has nothing after it.
    @Test func aDeviceThatLeftIsAColumnUntilThen() throws {
        let recordings = [
            Recording(folder: "", start: Self.start, samples: 20, hasEngineSpeed: true),
            Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 20),
        ]
        let rpm = try #require(try read(recordings).session[.rpm])
        #expect(rpm.count == 4 && rpm.times.allSatisfy { $0 < 2 })
    }

    /// The logger was started in the garage before the GPS had a fix, stopped, and started again
    /// on the way out: the first recording has no position at all, and the session begins with it.
    @Test func aFirstRecordingWithNoGPSStillBeginsTheSession() throws {
        var garage = Recording(folder: "", start: Self.start, samples: 10)
        garage.hasGPS = false
        let outing = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 50)
        let laps = [
            Lap(number: 1, start: outing.start + 1_000, finish: outing.start + 3_000),
            Lap(number: 2, start: outing.start + 3_000),
        ]
        let (table, session) = try read([garage, outing], laps: laps)
        #expect(table.recordings.map(\.lowerBound) == [0, 60])
        #expect(try #require(session[.distance]).values.first == 0)
        #expect(try #require(session[.speed]).times.first == 60)
        #expect(self.laps(session) == ["1 complete", "2 partial"])
        let first = try #require(session.laps.first)
        #expect(first.start == 61 && first.end == 63)
    }

    // MARK: - Which laps

    /// Stopped as the car crossed the line: the lap that finished there is a whole lap, and the
    /// one the file says began at that moment, with nothing recorded of it, is none.
    @Test func aSessionStoppedOnTheLineEndsWithAWholeLap() throws {
        let first = Recording(folder: "", start: Self.start, samples: 31)
        let second = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 51)
        let laps = [
            Lap(number: 1, start: first.start + 1_000, finish: first.end),
            Lap(number: 2, start: first.end),
            Lap(number: 3, start: second.start + 1_000, finish: second.start + 3_000),
            Lap(number: 4, start: second.start + 3_000),
        ]
        let (table, session) = try read([first, second], laps: laps)
        #expect(table.lapMarkers.map(\.number) == [1, 3])
        #expect(self.laps(session) == ["1 complete", "3 complete", "4 partial"])
        #expect(session.laps.first?.end == 3)
    }

    /// The number of the lap a stop cut short given to the first after the resume, or 1 again: no two laps have the
    /// same, by which they are looked up, and they have those the CSV of the session gives them (#1004).
    @Test(arguments: [2, 1]) func aRecordingThatCountsAgainIsCountedOn(from number: Int) throws {
        let first = Recording(folder: "", start: Self.start, samples: 51)
        let second = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 71)
        let laps = [
            Lap(number: 1, start: first.start + 1_000, finish: first.start + 3_000),
            Lap(number: 2, start: first.start + 3_000),
            Lap(number: number, start: second.start + 1_000, finish: second.start + 3_000),
            Lap(number: number + 1, start: second.start + 3_000, finish: second.start + 4_900),
            Lap(number: number + 2, start: second.start + 4_900),
        ]
        let (_, session) = try read([first, second], laps: laps)
        #expect(self.laps(session) == ["1 complete", "2 partial", "3 complete", "4 complete", "5 partial"])
        let best = try #require(LapDeltas.sessionBest(in: session))
        #expect(best.number == 4 && session.laps.first { $0.number == best.number } == best)

        // A project saved before keeps the numbers it had.
        var options = SessionBuilder.Options()
        options.legacyLapsAcrossStops = true
        let (_, saved) = try read([first, second], laps: laps, options: options)
        #expect(saved.laps.map(\.number) == [1, 2, number, number + 1, number + 2])
        #expect(saved.laps.map(\.start) == session.laps.map(\.start))
    }

    /// A mangled list's numbers may be as large as there are.
    @Test(arguments: [Int.max, .min]) func numbersThatCannotBeCountedOnAreRead(number: Int) throws {
        let first = Recording(folder: "", start: Self.start, samples: 51)
        let second = Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 51)
        let laps = [
            Lap(number: .max, start: first.start + 1_000),
            Lap(number: number, start: second.start + 1_000, finish: second.start + 3_000),
        ]
        #expect(try read([first, second], laps: laps).session.laps.count == 3)
        #expect(
            try read([first], laps: [Lap(number: number, start: first.start, finish: first.start + 3_000)])
                .session.laps.count == 2)
    }

    /// The whole day was one lap list: every recording but one a few seconds in the pit lane with
    /// no lap begun in it. Those are read, and have no lap.
    @Test func aRecordingWithNoLapInItIsStillRead() throws {
        let recordings = [
            Recording(folder: "", start: Self.start, samples: 10),
            Recording(folder: "resume_1/", start: Self.start + Self.minute, samples: 50),
            Recording(folder: "resume_2/", start: Self.start + 2 * Self.minute, samples: 10),
        ]
        let outing = recordings[1]
        let laps = [
            Lap(number: 1, start: outing.start + 1_000, finish: outing.start + 3_000),
            Lap(number: 2, start: outing.start + 3_000),
        ]
        let (table, session) = try read(recordings, laps: laps)
        #expect(table.recordings.count == 3)
        // The lap the stop cut short ends with its own recording, not with the session.
        #expect(
            table.lapMarkers == [
                RawLapMarker(number: 1, time: 63, start: 61),
                RawLapMarker(number: 2, time: 64.9, start: 63, isComplete: false),
            ])
        #expect(self.laps(session) == ["1 complete", "2 partial"])
        #expect(abs(try #require(session.timeRange).upperBound - 120.9) < 1e-6)
    }

    /// The same layouts as a build before read them: the recording at the top of the archive.
    @Test func anEarlierBuildsReadingIsTheFirstRecordingOfAnyOfThem() throws {
        var options = SessionBuilder.Options()
        options.legacyFirstRecordingOnly = true
        let recordings = (0...11).map { number in
            Recording(
                folder: number == 0 ? "" : "resume_\(number)/", start: Self.start + Int64(number) * Self.minute,
                samples: 5, hasEngineSpeed: number > 0)
        }
        let session = try read(recordings, options: options).session
        #expect(abs(try #require(session.timeRange).upperBound - 0.4) < 1e-6)
        #expect(try #require(session[.speed]).count == 5)
        #expect(session[.rpm]?.isEmpty != false, "the reader joined after the recording those builds read")
    }
}
