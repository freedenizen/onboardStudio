import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// What the reading sheet says after the last file has begun (#820): it sat at "Reading 15 of 15"
/// with a full bar for a minute while a recording that matched no session was read through for its
/// own GPS, and a folder already in the logbook took as long to say so.
@Suite("Reading a day: what it is doing, and what it need not (#820)", .serialized)
struct TrackDayImportStagesTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "stages-\(UUID().uuidString)"))
    }

    /// The stages a run was told of, in order.
    private final class Told: @unchecked Sendable {
        private let lock = NSLock()
        private var kinds: [TrackDayImport.Stage] = []
        func add(_ kind: TrackDayImport.Stage) { lock.withLock { kinds.append(kind) } }
        var all: [TrackDayImport.Stage] { lock.withLock { kinds } }
    }

    @Test func eachStageSaysWhatItIsDoingAndOnlyAFileCountsOnTheBar() {
        let step = TrackDayImport.Step(index: 14, count: 15, name: "GX010001.MP4")
        #expect(step.sentence == "Reading 15 of 15: GX010001.MP4…")
        #expect(step.fraction == 14.0 / 15.0)
        let video = step.entering(.videoGPS)
        #expect(
            video.sentence == "Reading 15 of 15: no session was logged during GX010001.MP4, so its own GPS is read…")
        #expect(video.fraction == nil, "a whole video read through is no fifteenth of the work")
        let filing = step.entering(.filing)
        #expect(filing.sentence == "Putting the files read on their days…")
        #expect(filing.fraction == nil)
        #expect(filing.index == filing.count)
        // The next file is back on the bar.
        #expect(TrackDayImport.Step(index: 3, count: 15, name: "b.csv").fraction == 3.0 / 15.0)
    }

    @Test func theActivityBarFollowsTheStage() {
        let step = TrackDayImport.Step(index: 2, count: 4, name: "a.csv")
        #expect(TrackDayImport.Activity(phase: .reading, step: step).fraction == 0.5)
        let video = TrackDayImport.Activity(phase: .reading, step: step.entering(.videoGPS))
        #expect(video.fraction == nil)
        #expect(video.line == step.entering(.videoGPS).sentence)
        let filing = TrackDayImport.Activity(phase: .reading, step: step.entering(.filing))
        #expect(filing.line == "Putting the files read on their days…")
        // The Logbook's empty list does not say "Reading file 5 of 4".
        #expect(filing.fillingSentence == "Files are being added to the logbook.")
        let reading = TrackDayImport.Activity(phase: .reading, step: step)
        #expect(reading.fillingSentence == "Reading file 3 of 4 into the logbook.")
    }

    /// A file alone on its date, with no day chosen, waits for a second of its day and is filed —
    /// or asked about — once every file is read: that stage is told.
    @Test func filingTheFilesThatWaitedIsAStageOfItsOwn() async {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let told = Told()
        let reports = await TrackDayImport.run(
            [Self.fixtures.appending(path: "racechrono-v3.csv")], into: logbook, strays: .kept,
            stage: { told.add($0) })
        #expect(reports.count == 1)
        #expect(told.all == [.filing])
        // Again: it is in the logbook, so nothing waits and nothing is filed.
        let again = Told()
        let second = await TrackDayImport.run(
            [Self.fixtures.appending(path: "racechrono-v3.csv")], into: logbook, strays: .kept,
            stage: { again.add($0) })
        #expect(!second.isEmpty && !second.contains { !$0.isAlreadyThere })
        #expect(again.all.isEmpty)
    }

    /// A recording the logbook has is known by its first mebibyte and its length before it is
    /// probed (#820): a folder already in the logbook read every recording's clock from its
    /// telemetry first, to find it was there. A file that is no video at all, with the
    /// fingerprint of one on a day, shows it: probed, it could not be read.
    @Test func aKnownRecordingIsKnownBeforeItIsProbed() async throws {
        let logbook = temporaryLogbook()
        let folder = FileManager.default.temporaryDirectory.appending(path: "stages-clip-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clipURL = folder.appending(path: "GX010001.MP4")
        try Data((0..<(3 << 19)).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: clipURL)
        let (fingerprint, bytes) = try ClipMatcher.fingerprint(of: clipURL)
        var day = TrackDay(date: Date(timeIntervalSince1970: 1_787_500_000), trackName: "Test Circuit")
        let known = ClipRecord(path: "/card/GX010001.MP4", byteCount: bytes, fingerprint: fingerprint)
        day.clips = [known]
        try logbook.saveDay(day)

        let told = Told()
        let reports = await TrackDayImport.run([folder], into: logbook, strays: .kept, stage: { told.add($0) })
        let report = try #require(reports.first)
        guard case .clipAlreadyThere(let found) = report.outcome else {
            Issue.record("probed rather than known: \(report.line)")
            return
        }
        #expect(found == known)
        #expect(told.all.isEmpty)
    }
}
