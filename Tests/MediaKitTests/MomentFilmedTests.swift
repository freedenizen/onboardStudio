import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// R39-11 (#790): a camera recording a few seconds long that times no lap is a moment filmed — the
/// grid, the pit lane — kept on its day as a clip, not made a session with no laps that counts
/// among the day's.
@Suite("A recording too short to be a session (#790)", .serialized)
struct MomentFilmedTests {
    let sheet = AddFilesSheetTests()

    /// A recording a few seconds long that times no lap is kept on its day as a clip to assign,
    /// not made a session with no laps that counts among the day's.
    @Test func aRecordingTooShortForALapStaysAClip() throws {
        let logbook = sheet.temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, _) = try sheet.day(withSessionsAt: [], in: logbook)
        let gps = AddFilesSheetTests.fixtures.appending(path: "track.gpx")
        let reports = TrackDayImport.place(
            [sheet.stray(recordedAt: AddFilesSheetTests.noon.addingTimeInterval(-86_400), file: gps)], onto: day,
            into: logbook)
        let report = try #require(reports.first)
        #expect(!report.madeSession && report.addedEntry == nil, "\(report.line)")
        let (clip, session) = try #require(sheet.clip(of: report))
        #expect(session == nil && clip.sessionID == nil)
        #expect(logbook.sessions(of: day).isEmpty && logbook.entries().isEmpty, "no session of its own")
        #expect(logbook.day(id: day.id)?.clips.map(\.id) == [clip.id], "kept on the day")
        #expect(
            report.line.hasSuffix(
                ": too short to be a session of its own, and no session at that time; assign it under Clips on "
                    + "the day"), "\(report.line)")
    }

    /// What counts as a moment filmed: no laps, no runs, and shorter than the shortest session —
    /// the session read from it, else the recording, saying how long. Nothing saying, it is a session.
    @Test func aMomentFilmedHasNoLapsAndIsShort() {
        let clip = ClipRecord(path: "/day/GX010042.MP4", byteCount: 1, fingerprint: "f", durationSeconds: 8)
        var entry = LogbookEntry(
            file: .init(path: "/day/GX010042.MP4", contentHash: "h", byteCount: 1, importerID: "x"))
        #expect(TrackDayImport.isMomentFilmed(entry, clip: clip, shortest: 30), "the recording's own length")
        #expect(!TrackDayImport.isMomentFilmed(entry, clip: clip, shortest: 8), "as long as the shortest")
        entry.durationSeconds = 600
        #expect(!TrackDayImport.isMomentFilmed(entry, clip: clip, shortest: 30), "the session's length first")
        entry.durationSeconds = 8
        entry.laps = [.init(number: 1, seconds: 7.5, isComplete: true)]
        #expect(!TrackDayImport.isMomentFilmed(entry, clip: clip, shortest: 30), "a lap timed is a session")
        let unknown = ClipRecord(path: "/day/GX010043.MP4", byteCount: 1, fingerprint: "g")
        let lapless = LogbookEntry(file: .init(path: "/day/x", contentHash: "i", byteCount: 1, importerID: "x"))
        #expect(!TrackDayImport.isMomentFilmed(lapless, clip: unknown, shortest: 30), "no length known")
        #expect(TrackDayImport.shortestSession == 30)
    }
}
