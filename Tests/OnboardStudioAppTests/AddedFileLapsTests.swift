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

    @Test func itsSessionListsTheLapsTheVideoShows() async throws {
        let url = try lapless()
        let file = try FormatDetector.importSession(at: url)
        let circuit = try #require(CircuitCatalog.identify(file)).circuit
        try #require(circuit.id == Self.key && file.laps.isEmpty)
        try #require(TrackLibrary.app.definition(id: Self.key) == nil, "another suite keeps something for the circuit")
        let line = try LapLineSpec(
            latitude: #require(file[.latitude]).values[20], longitude: #require(file[.longitude]).values[20])
        try TrackLibrary.app.save(
            TrackDefinition(
                circuitID: circuit.id, name: circuit.name, latitude: circuit.latitude, longitude: circuit.longitude,
                startFinish: line))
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
        let shown = { editor.project.dataInputs.first.flatMap { editor.sessions[$0.id] } }
        for _ in 0..<400 where entry == nil || shown()?.laps.isEmpty != false {
            try await Task.sleep(for: .milliseconds(25))
        }
        let session = try #require(entry)
        try #require(session.file.path == url.path, "it is another suite's session")
        let video = try #require(shown())
        #expect(session.completeLapCount > 1 && session.bestLap != nil && !session.corners.isEmpty)
        #expect(session.laps.map(\.seconds) == video.laps.listed.map(\.duration))
        #expect(session.lapTiming?.line == line && session.lapTiming?.source == .circuit)
    }
}
