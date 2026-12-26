import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// What was made from a session's laps, once the session is timed by another line (#934): a video goes on with
/// the lap it drew, and the windows on show follow.
@Suite("What was made of a session timed another way since (#934)", .serialized)
struct RetimedReferenceTests {
    let video = VideoMappingReadingTests()

    /// The laps a video drew of another session: the personal best and the coaching reference.
    struct Drawn: Equatable {
        var best: LapProfile.Window
        var reference: LapProfile.Window
        var phrase: String

        init(_ loaded: ProjectCompiler.LoadedProject) throws {
            let id = try #require(loaded.project.dataInputs.first?.id)
            let track = try #require(loaded.coaching[id])
            best = try #require(loaded.personalBests[id]).window
            reference = track.reference.window
            phrase = track.referencePhrase
        }
    }

    /// A line that gives `entry` another number for its best lap than its file has.
    func renumbering(_ entry: LogbookEntry, by timing: (LapLineSpec) -> SessionTiming) throws -> LogbookEntry {
        let session = try ProjectCompiler.importData(at: CornerExportsTests.fixture, settings: DataInputSettings())
        let (latitude, longitude) = (try #require(session[.latitude]), try #require(session[.longitude]))
        for index in stride(from: 40, to: 240, by: 20) {
            var timed = entry
            let line = LapLineSpec(latitude: latitude.values[index], longitude: longitude.values[index])
            let outcome = LogbookReferences.retime(&timed, by: timing(line), through: LogbookMappings(), tracks: nil)
            if outcome == .read, timed.bestLapNumber != entry.bestLapNumber { return timed }
        }
        throw NoSuchLine()
    }
    struct NoSuchLine: Error {}

    /// Its personal best and `.logbook(id, lap: nil)`, before and after, with and without a lap left out.
    @Test(arguments: [false, true]) func aVideoDrawsTheLapItDrewBefore(leavingOneOut: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: video.directory) }
        var best = try video.session("best.csv", car: "Blue")
        let visit = try video.session("own.csv", car: "Red", slower: 5)
        best.lapTiming = .file()
        if leavingOneOut {
            // Its best, kept by the moment it was driven.
            let read = try #require(LogbookReferences.load(best, through: LogbookMappings(), tracks: nil))
            let lap = try #require(read.laps.first { $0.number == best.bestLapNumber })
            let isMarked = best.markLap(lap.number, as: .other, in: read)
            #expect(isMarked)
        }
        try video.logbook.save(best)
        let project = video.video(of: video.data(visit, copy: nil), against: best)
        let loaded = try await video.load(project)
        let before = try Drawn(loaded)
        for timing in [{ .own($0) }, { .circuit($0) }] as [(LapLineSpec) -> SessionTiming] {
            let timed = try renumbering(best, by: timing)
            try video.logbook.save(timed)
            #expect(try Drawn(await video.load(project)) == before)
            #expect(try Drawn(await video.load(project, reusing: loaded)) == before)
        }
    }

    /// A lap named in the video is the file's of that number, whatever the Logbook counts.
    @Test func aLapNamedInAVideoIsTheFilesLapOfThatNumber() async throws {
        defer { try? FileManager.default.removeItem(at: video.directory) }
        let best = try video.session("best.csv", car: "Blue")
        let visit = try video.session("own.csv", car: "Red", slower: 5)
        var project = video.video(of: video.data(visit, copy: nil), against: best)
        project.coaching?.reference = .logbook(entryID: best.id, lap: 2)
        let before = try Drawn(await video.load(project))
        try video.logbook.save(try renumbering(best) { .own($0) })
        #expect(try Drawn(await video.load(project)) == before)
        // One chosen for a video now is not named by the Logbook's number.
        let timed = try #require(video.logbook.entry(id: best.id))
        #expect(LogbookReferences.bestLapToKeep(of: timed, inVideo: true) == nil)
        #expect(LogbookReferences.bestLapToKeep(of: timed, inVideo: false) == timed.bestLapNumber)
        #expect(LogbookReferences.bestLapToKeep(of: best, inVideo: true) == best.bestLapNumber)
    }

    // MARK: - The Analysis and Replay windows

    static func offered(_ laps: [(start: Double, seconds: Double)]) -> OfferedLaps {
        OfferedLaps(
            of: TelemetrySession(
                info: SessionInfo(sourceFormat: "test"), channels: [],
                laps: laps.enumerated().map {
                    Lap(
                        number: $0.offset + 1, start: $0.element.start, end: $0.element.start + $0.element.seconds,
                        isComplete: true)
                }))
    }

    @Test func theLapsChosenFollowTheSession() {
        let old = Self.offered([(10, 60), (70, 62), (132, 61), (193, 59)])
        // Timed elsewhere: no lap of it is one of those.
        let moved = Self.offered([(40, 61), (101, 63), (164, 58)])
        #expect(moved.chosen(["a#4", "a#1"], of: "a", before: old) == ["a#3", "a#1"], "its quickest, in their places")
        #expect(moved.chosen(["b#2", "a#2"], of: "a", before: old) == ["b#2", "a#3"], "another session's stays")
        #expect(moved.chosen(["a#1", "a#2", "a#3", "a#4"], of: "a", before: old).count == 3, "no more than it has")
        #expect(moved.chosen(["ab#1"], of: "a", before: old) == ["ab#1"])
        #expect(Self.offered([]).chosen(["a#1"], of: "a", before: old).isEmpty)
        // The same line with a first crossing ignored: the same laps, numbered from another.
        let renumbered = Self.offered([(70, 62), (132, 61), (193, 59)])
        #expect(renumbered.chosen(["a#4", "a#2"], of: "a", before: old) == ["a#3", "a#1"])
        #expect(renumbered.chosen(["a#1", "a#4"], of: "a", before: old) == ["a#2", "a#3"], "the first is gone")
        #expect(old.chosen(["a#2"], of: "a", before: old) == ["a#2"])
    }

    /// The laps on offer of a session read, and of one not read yet, are those of its timing now.
    @Test func theLapsOnOfferAreThoseItHasNow() async throws {
        let files = FileTimingTests()
        defer { files.forget() }
        var entry = try await files.add(FileTimingTests.counted)
        let old = OfferedLaps(of: try files.read(entry))
        let line = try FileTimingTests.line(at: 60)
        let outcome = LogbookReferences.retime(
            &entry, by: .own(line), through: LogbookMappings(), tracks: files.tracks)
        try #require(outcome == .read)
        let new = OfferedLaps(of: try files.read(entry))
        #expect(new.laps.map(\.seconds) == OfferedLaps(of: entry).laps.map(\.seconds) && new != old)
        let chosen = new.chosen(["a#1", "a#2"], of: "a", before: old)
        #expect(Set(chosen).count == 2)
        let quickest = new.laps.min { ($0.seconds ?? .infinity) < ($1.seconds ?? .infinity) }
        #expect(chosen.first == quickest.map { "a#\($0.number)" }, "as a window opened now begins")
    }
}
