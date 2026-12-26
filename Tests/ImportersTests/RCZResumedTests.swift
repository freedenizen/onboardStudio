import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// #1002: a RaceChrono session that was stopped after each outing and resumed for the next is one
/// archive, with the first recording at its top and each later one in a `resume_N/` folder. Only
/// the first was read, so the laps of the rest of the day were listed with no data under them.
///
/// `.archives/resumed.rcz` is three recordings half an hour apart: two timed laps and the lap the
/// stop cut short, then a third of a second from the GPS alone, then three laps again.
@Suite("A RaceChrono session that was resumed (#1002)")
struct RCZResumedTests {
    static let fixture = ".archives/resumed.rcz"

    func table() throws -> RawTable {
        try RCZImporter().importFile(at: try Fixtures.url(Self.fixture))
    }

    func session(_ options: SessionBuilder.Options = .init()) throws -> TelemetrySession {
        try RCZImporter().importSession(at: try Fixtures.url(Self.fixture), options: options)
    }

    func laps(_ session: TelemetrySession) -> [String] {
        session.laps.map { "\($0.number) \($0.isComplete ? "complete" : "partial")" }
    }

    @Test func aMemberInAResumeFolderBelongsToThatRecording() throws {
        #expect(RCZImporter.Name("channel_1_100_0_4_0")?.recording == 0)
        let resumed = try #require(RCZImporter.Name("resume_2/channel_1_100_0_4_0"))
        #expect(resumed.recording == 2)
        #expect(resumed.deviceType == 1 && resumed.deviceID == 100 && resumed.channel == 4 && resumed.canID == nil)
        #expect(RCZImporter.Name("resume_3/channel2_12_200_10024_10024_3")?.isValues == true)
        // Nothing else in a folder is a channel of the session's.
        #expect(RCZImporter.Name("backup/channel_1_100_0_4_0") == nil)
        #expect(RCZImporter.Name("resume_0/channel_1_100_0_4_0") == nil)
        #expect(RCZImporter.Name("resume_x/channel_1_100_0_4_0") == nil)
        #expect(RCZImporter.Name("resume_1/resume_2/channel_1_100_0_4_0") == nil)
    }

    @Test func everyRecordingIsRead() throws {
        let table = try table()
        #expect(table.recordings.count == 3)
        #expect(table.recordings.map(\.lowerBound) == [0, 1_800, 3_600])
        // The accelerometer writes one record more than the GPS, and the middle recording has none.
        #expect(zip(table.recordings.map(\.upperBound), [4.8, 1_800.36, 3_604.8]).allSatisfy { abs($0 - $1) < 1e-6 })
        #expect(table.times == table.times.sorted() && Set(table.times).count == table.times.count)

        let session = try session()
        #expect(try #require(session[.speed]).count == 120 + 10 + 120)
        #expect(abs(try #require(session.timeRange).upperBound - 3_604.8) < 1e-6)
    }

    /// The GPS counts its distance from zero in each recording; the session's carries on, as
    /// `lengthDistance` in `session.json` does. Left as written it ran backwards twice, and the
    /// session was as long as its longest recording.
    @Test func distanceCarriesOnFromOneRecordingToTheNext() throws {
        let distance = try #require(try session()[.distance])
        #expect(zip(distance.values, distance.values.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(abs(try #require(distance.maxValue) - (142.8 + 10.8 + 142.8)) < 1e-6)
        #expect(distance.values[120] == 142.8, "the second recording begins where the first ended")
    }

    /// A device that logged in some recordings and not in others is one column with what it has.
    @Test func aChannelIsOneColumnAcrossTheRecordingsItWasLoggedIn() throws {
        let table = try table()
        #expect(table.columns.map(\.name) == ["latitude", "longitude", "distance", "speed", "x_acc", "rpm"])
        let session = try session()
        let rpm = try #require(session[.rpm])
        #expect(rpm.count == 48 + 48)
        #expect(rpm.times.allSatisfy { $0 <= 4.8 || $0 >= 3_600 }, "the car's devices were off in the middle one")
        #expect(try #require(session[.aux("x_acc")]).count == 121 + 121)
    }

    @Test func theLapsOfEveryRecordingAreWholeLaps() throws {
        let session = try session()
        #expect(laps(session) == ["1 complete", "2 complete", "3 partial", "4 complete", "5 complete", "6 partial"])
        for lap in session.laps where lap.isComplete {
            #expect(abs(try #require(lap.duration) - 1.6) < 1e-6)
        }
    }

    /// The lap being driven when the session was stopped has no finish. It ends with its recording,
    /// unfinished, as the last lap of any archive ends with the data; nothing is timed across the
    /// half hour in the paddock.
    @Test func theLapAStopCutShortEndsWithItsRecording() throws {
        let table = try table()
        #expect(table.lapMarkers.map(\.number) == [1, 2, 3, 4, 5])
        #expect(table.lapMarkers.map(\.isComplete) == [true, true, false, true, true])
        let session = try session()
        let cutShort = try #require(session.laps.first { $0.number == 3 })
        #expect(abs(cutShort.start - 4.0) < 1e-6)
        #expect(abs(try #require(cutShort.end) - 4.8) < 1e-6)
        // The last recording's is the builder's, as in every archive: from the last finish to the end.
        let last = try #require(session.laps.last)
        #expect(abs(last.start - 3_604.0) < 1e-6)
        #expect(abs(try #require(last.end) - 3_604.8) < 1e-6)
    }

    // MARK: - The lap list

    func markers(_ laps: String, origin: Int64 = 0, recordings: [ClosedRange<Int64>]) throws -> [RawLapMarker] {
        let json = Data(#"{"laps":[\#(laps)]}"#.utf8)
        return try JSONDecoder().decode(RCZSessionJSON.self, from: json)
            .lapMarkers(origin: origin, recordings: recordings)
    }

    @Test func aLapIsNotTimedAcrossTwoRecordings() throws {
        // Begun in the first recording and finished, the file says, in the second.
        let across = #"{"number":1,"startTimestamp":4000,"finishTimestamp":61000}"#
        let read = try markers(across, recordings: [0...5_000, 60_000...65_000])
        #expect(read == [RawLapMarker(number: 1, time: 5, start: 4, isComplete: false)])
    }

    @Test func anArchiveRecordedInOneGoListsItsLapsAsItAlwaysDid() throws {
        let laps = [
            #"{"number":1,"startTimestamp":1000,"finishTimestamp":3000}"#,
            // Past the end of the data: listed all the same, as it was.
            #"{"number":2,"startTimestamp":3000,"finishTimestamp":9000}"#,
            #"{"number":3,"startTimestamp":9000}"#,
        ].joined(separator: ",")
        let read = try markers(laps, recordings: [0...5_000])
        #expect(read == [RawLapMarker(number: 1, time: 3, start: 1), RawLapMarker(number: 2, time: 9, start: 3)])

        let whole = try RCZImporter().importFile(at: try Fixtures.url("session.rcz"))
        #expect(whole.recordings.isEmpty)
        #expect(whole.lapMarkers.map(\.isComplete) == [true, true])
    }

    /// A damaged archive's times can be further apart than a count of milliseconds holds; such a
    /// lap is left out, and reading the list does not stop the app.
    @Test func aLapWhoseTimesAreTooFarApartToCountIsLeftOut() throws {
        let absurd = #"{"number":1,"startTimestamp":1000,"finishTimestamp":9223372036854775807}"#
        #expect(try markers(absurd, origin: -5_000, recordings: [-5_000...5_000]).isEmpty)
    }

    // MARK: - A project saved by an earlier build

    /// Such a project drew the first recording and listed the later laps with nothing in them: its
    /// best lap, its lap count and its distance are what its objects show, so it keeps them.
    @Test func aProjectSavedBeforeReadsTheFirstRecordingAsItDid() throws {
        var options = SessionBuilder.Options()
        options.legacyFirstRecordingOnly = true
        let session = try session(options)
        #expect(abs(try #require(session.timeRange).upperBound - 4.8) < 1e-6)
        #expect(try #require(session[.speed]).count == 120)
        #expect(abs(try #require(session[.distance]?.maxValue) - 142.8) < 1e-6)
        #expect(laps(session) == ["1 complete", "2 complete", "4 partial", "5 partial"])

        let table = RCZImporter().table(try self.table(), readWith: options)
        #expect(table.recordings.isEmpty && (table.times.last ?? 0) <= 4.8)
    }
}
