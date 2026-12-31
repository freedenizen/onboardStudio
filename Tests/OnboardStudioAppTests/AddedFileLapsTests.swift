import AppKit
import Foundation
import Importers
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// A file with no laps of its own that is added to a video is a session with the laps its circuit's line gives, as one
/// added in the Logbook is (#989).
@MainActor
@Suite("A file with no laps added to a video has its circuit's in the Logbook (#989)", .serialized)
struct AddedFileLapsTests {
    /// Kirkistown: a circuit that is no other suite's, as they share the library.
    private static let key = "Q6415707"
    private let directory = FileManager.default.temporaryDirectory.appending(path: "added-\(UUID().uuidString)")

    init() throws {
        try AppTestSupport.requireOwnFolders()
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The fixture's drive at that circuit, without the laps its logger counted, and stopped some seconds sooner: with
    /// neither a date nor laps, one as long and as far as another suite's would be another file of that session.
    private func lapless() throws -> URL {
        let text = try CoachingPlanTests.moved(
            CoachingPlanTests.fixture(".circuit/coaching-laps-at-circuit.csv"), to: Self.key)
        var lap: Int?
        let lines = text.split(separator: "\n").filter { !$0.hasPrefix("# Lap") }.map { line in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false)
            if line.hasPrefix("Time,") { lap = cells.firstIndex(of: "Lap") }
            if let lap, cells.count > lap { cells.remove(at: lap) }
            return cells.joined(separator: ",")
        }
        let url = directory.appending(path: "phone.csv")
        try lines.dropLast(37).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A line across the drive at position `index`.
    private static func line(of file: TelemetrySession, at index: Int) throws -> LapLineSpec {
        try LapLineSpec(
            latitude: #require(file[.latitude]).values[index], longitude: #require(file[.longitude]).values[index])
    }

    /// The file added to a video at its circuit, which has a line and `sectors`, with `own` set in the video at once, while
    /// the file is still being read. `check` is given its session, the video's settings and the circuit's line.
    private func added(
        own: (TelemetrySession) throws -> LapLineSpec?, sectors: SectorSpec = SectorSpec(),
        check: (LogbookEntry, DataInputSettings, LapLineSpec) throws -> Void
    ) async throws {
        let url = try lapless()
        let file = try FormatDetector.importSession(at: url)
        let circuit = try #require(CircuitCatalog.identify(file)).circuit
        try #require(circuit.id == Self.key && file.laps.isEmpty)
        try #require(TrackLibrary.app.definition(id: Self.key) == nil, "another suite keeps something for the circuit")
        let line = try Self.line(of: file, at: 20)
        try TrackLibrary.app.save(
            TrackDefinition(
                circuitID: circuit.id, name: circuit.name, latitude: circuit.latitude, longitude: circuit.longitude,
                startFinish: line, sectors: sectors))
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        var entry: LogbookEntry? {
            editor.project.dataInputs.first?.dataSettings?.logbookEntryID.flatMap { AppLogbook.shared.entry(id: $0) }
        }
        defer {
            try? TrackLibrary.app.remove(id: Self.key)
            if let entry, entry.file.path == url.path {
                try? AppLogbook.shared.remove(id: entry.id)
                entry.trackDayID.map { try? AppLogbook.shared.removeDay(id: $0) }
            }
            LogbookModel.shared.reload()
            try? FileManager.default.removeItem(at: directory)
        }
        editor.addDataInput(at: url, fromLogbook: false, entryID: nil)
        let id = try #require(editor.project.dataInputs.first?.id)
        if let own = try own(file) {
            editor.updateInput(id, name: "Set Start/Finish") {
                guard case .data(var settings) = $0.kind else { return }
                settings.lapLine = own
                $0.kind = .data(settings)
            }
        }
        // Entered, and then read again by what the video took from the circuit or the session.
        func isRead() -> Bool {
            guard let settings = editor.project.input(id)?.dataSettings, settings.circuitID != nil else { return false }
            return editor.loaded?.project.input(id)?.dataSettings == settings
        }
        for _ in 0..<400 where entry == nil || !isRead() { try await Task.sleep(for: .milliseconds(25)) }
        let session = try #require(entry)
        try #require(session.file.path == url.path, "it is another suite's session")
        try check(session, #require(editor.project.input(id)?.dataSettings), line)
        #expect(session.laps.map(\.seconds) == editor.sessions[id]?.laps.listed.map(\.duration))
    }

    @Test func itsSessionListsTheLapsTheVideoShows() async throws {
        func check(session: LogbookEntry, settings: DataInputSettings, circuits: LapLineSpec) {
            #expect(session.completeLapCount > 1 && session.bestLap != nil && !session.corners.isEmpty)
            #expect(session.lapTiming?.line == circuits && session.lapTiming?.source == .circuit)
        }
        try await added(own: { _ in nil }, check: check)
    }

    /// A line the driver sets while the file is being read is the video's and its session's, and not overruled by the
    /// circuit's, whose sectors both take (#985).
    @Test func aLineSetMeanwhileIsKeptInBoth() async throws {
        let sectors = SectorSpec(mode: .equalDistance, count: 4)
        func check(session: LogbookEntry, settings: DataInputSettings, circuits: LapLineSpec) {
            #expect(settings.lapLine != circuits && session.lapTiming?.line == settings.lapLine)
            #expect(session.lapTiming?.source == .own && session.completeLapCount > 1)
            #expect(settings.sectors == sectors && session.lapTiming?.sectors == sectors)
        }
        try await added(own: { try Self.line(of: $0, at: 60) }, sectors: sectors, check: check)
    }

    /// One the car never crosses times nothing: both have the circuit's.
    @Test func aLineSetMeanwhileAndNeverCrossedGivesWayInBoth() async throws {
        func own(_ file: TelemetrySession) throws -> LapLineSpec {
            var line = try Self.line(of: file, at: 60)
            line.latitude += 0.02
            return line
        }
        func check(session: LogbookEntry, settings: DataInputSettings, circuits: LapLineSpec) {
            #expect(settings.lapLine == circuits && session.lapTiming?.line == circuits)
            #expect(session.completeLapCount > 1)
        }
        try await added(own: own, check: check)
    }
}
