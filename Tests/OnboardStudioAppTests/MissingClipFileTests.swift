import AppKit
import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// A session's clip is lined up with it and covers the laps looked at, and its file is not where it was, or cannot be
/// read. Analysis and Coaching said that no clip covered them.
@MainActor
@Suite("A clip that covers the lap and cannot be opened is said to be so (#1016)", .serialized)
struct MissingClipFileTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "missing-clip-\(UUID().uuidString)")

    /// A day no other suite's session was driven on.
    private static let day = Date(timeIntervalSince1970: 1_100_000_000)

    init() throws {
        try AppTestSupport.requireOwnFolders()
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    enum Clip: CaseIterable {
        case gone, unreadable, elsewhere
        /// What Analysis says of a lap.
        var words: String {
            switch self {
            case .gone: "its clip could not be found where it was"
            case .unreadable: "its clip's picture cannot be read"
            case .elsewhere: "none of its session's clips covers it"
            }
        }
        /// Why Watch has nothing, where a clip covers the corner.
        var problem: MissingPicture? {
            switch self {
            case .gone: .notFound
            case .unreadable: .unreadable
            case .elsewhere: nil
            }
        }
    }

    /// A session with one clip, placed by hand from its start, or long after its end.
    private func session(_ clip: Clip) throws -> LogbookEntry {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/coaching-laps.csv")
        let url = directory.appending(path: "laps.csv")
        try (Data(contentsOf: fixture) + Data("# \(url.path)\n".utf8)).write(to: url)
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv", circuitID: nil,
            car: "Red")
        entry.date = Self.day
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        entry = try #require(LogbookModel.shared.entry(id: entry.id))

        // Two chapters: one file alone is only found when the clip is opened, and read when it is played.
        let files = ["one.mp4", "two.mp4"].map { directory.appending(path: $0) }
        if clip != .gone { for file in files { try Data("no picture".utf8).write(to: file) } }
        var record = ClipRecord(
            path: files[0].path, byteCount: 1, fingerprint: "missing", chapterPaths: [files[1].path],
            durationSeconds: 600, sessionID: entry.id, matchedBy: .byHand)
        record.lineUpByHand(at: clip == .elsewhere ? 10_000 : 0)
        var day = try #require(LogbookModel.shared.days.first { $0.id == entry.trackDayID })
        day.clips = [record]
        LogbookModel.shared.saveDay(day)
        return entry
    }

    private func leaveNothing(_ entry: LogbookEntry) {
        try? AppLogbook.shared.remove(id: entry.id)
        if let day = entry.trackDayID { try? AppLogbook.shared.removeDay(id: day) }
        try? FileManager.default.removeItem(at: directory)
        LogbookModel.shared.reload()
    }

    @Test(arguments: Clip.allCases)
    func analysisSaysWhatIsWrongWithTheClip(clip: Clip) async throws {
        let entry = try session(clip)
        defer { leaveNothing(entry) }
        let model = LapAnalysisModel()
        model.show(entry: entry)
        for _ in 0..<400 where model.analysis == nil || model.isBuilding {
            try await Task.sleep(for: .milliseconds(25))
        }
        let analysis = try #require(model.analysis)
        let laps = analysis.traces.map(\.label)
        #expect(laps.count == 2)
        #expect(model.missingPictures(in: analysis) == laps.map { "No picture of \($0): \(clip.words)." })
    }

    /// The Analysis window's model outlives the window. Asked for the session it has, once the file is back, it has the
    /// picture and says nothing more of it.
    @Test func analysisOpenedAgainLooksForTheClipAgain() async throws {
        let entry = try session(.gone)
        defer { leaveNothing(entry) }
        let model = LapAnalysisModel()
        model.show(entry: entry)
        for _ in 0..<400 where model.analysis == nil || model.isBuilding {
            try await Task.sleep(for: .milliseconds(25))
        }
        let analysis = try #require(model.analysis)
        #expect(model.missingPictures(in: analysis).count == 2 && model.pictured == nil)

        let video = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-3s.mp4")
        for name in ["one.mp4", "two.mp4"] {
            try FileManager.default.copyItem(at: video, to: directory.appending(path: name))
        }
        model.show(entry: entry)
        for _ in 0..<200 where !model.missingPictures(in: analysis).isEmpty {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(model.missingPictures(in: analysis).isEmpty && model.pictured != nil)
    }

    @Test(arguments: Clip.allCases)
    func watchSaysWhatIsWrongWithTheClip(clip: Clip) async throws {
        let entry = try session(clip)
        defer { leaveNothing(entry) }
        let source = LogbookCoachingSource(entry: entry)
        await source.load()
        let read = try #require(source.session)
        let lap = try #require(read.laps.first { $0.number == 2 })
        let analysis = try #require(CoachingAnalysis.analyse(lap: lap, reference: .sessionBest, in: read))
        let corner = try #require(analysis.top.first).corner
        let selection = CoachingSelection(
            input: try #require(source.input), lapNumber: 2, reference: .sessionBest, alignByPosition: false,
            sessionStamp: 0)
        let found = await source.watchClips(
            for: corner, analysis: analysis, selection: selection)
        #expect(found.clips.isEmpty && found.problem == clip.problem)
    }
}
