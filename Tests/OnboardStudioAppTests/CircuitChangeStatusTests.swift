import AppKit
import Foundation
import Importers
import ProjectModel
import SwiftUI
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// What the status line says while the sessions at a circuit are looked at, and once its change is asked about (#1100).
@MainActor
@Suite("What is said of a circuit that is changed (#1100)", .serialized)
struct CircuitChangeStatusTests {
    /// A circuit that is no other suite's, as they share the library, and that the app has no line for.
    private static let key = "Q172894"
    private let directory = FileManager.default.temporaryDirectory.appending(path: "change-\(UUID().uuidString)")

    init() throws {
        try AppTestSupport.requireOwnFolders()
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The fixture's drive at that circuit, for which a line is kept.
    private func driveWithALineKept() throws -> URL {
        let url = directory.appending(path: "laps.csv")
        try CoachingPlanTests.moved(
            CoachingPlanTests.fixture(".circuit/coaching-laps-at-circuit.csv"), to: Self.key
        ).write(to: url, atomically: true, encoding: .utf8)
        let file = try FormatDetector.importSession(at: url)
        let circuit = try #require(CircuitCatalog.identify(file)).circuit
        try #require(circuit.id == Self.key && LogbookModel.shared.shippedDefinition(Self.key) == nil)
        try #require(TrackLibrary.app.definition(id: Self.key) == nil, "another suite keeps something for the circuit")
        var kept = TrackDefinition(beginning: circuit, configuration: nil)
        kept.startFinish = try LapLineSpec(
            latitude: #require(file[.latitude]).values[20], longitude: #require(file[.longitude]).values[20])
        try TrackLibrary.app.save(kept)
        return url
    }

    private func leaveNothing() {
        try? TrackLibrary.app.remove(id: Self.key)
        try? FileManager.default.removeItem(at: directory)
        LogbookModel.shared.reload()
    }

    /// The sessions were looked at within the half second after which that is said, and the main thread came to neither
    /// until later: with the question up, the line does not go on saying that they are being looked at.
    @Test func withTheQuestionUpAVideoSaysNothingMore() async throws {
        defer { leaveNothing() }
        var settings = DataInputSettings()
        settings.circuitID = Self.key
        let input = try Input(
            label: "laps", source: MediaReference(path: driveWithALineKept().path), kind: .data(settings))
        var project = Project()
        project.inputs = [input]
        let editor = EditorModel(document: ProjectDocument(project: project), fileURL: nil)
        editor.scheduleCompile()
        for _ in 0..<400 where editor.sessions.isEmpty || editor.compileReads != nil {
            try await Task.sleep(for: .milliseconds(25))
        }

        // What was kept goes, with nothing in its place: that is asked about first.
        editor.resetTrackDefinition(for: input.id)
        try #require(editor.laps.circuitAsking != nil, "nothing was begun")
        // Both the look and the wait to say so have begun by the time this goes on.
        await Task.yield()
        MainThread.keepBusy()
        for _ in 0..<400 where editor.laps.circuitAsk == nil { try await Task.sleep(for: .milliseconds(25)) }
        #expect(editor.laps.circuitAsk?.question.kind == .removal)
        #expect(editor.statusMessage == nil)
    }

    /// The same of the circuit's card in the Logbook, whose line is under the table.
    @Test func withTheQuestionUpTheLogbookSaysNothingMore() async throws {
        let model = LogbookModel.shared
        defer {
            model.circuitQuestion = nil
            leaveNothing()
        }
        _ = try driveWithALineKept()
        model.reload()
        let held = HeldWindow()
        let host = NSHostingView(rootView: HeldWindowView(held: held))
        host.frame = NSRect(x: 0, y: 0, width: 100, height: 100)
        host.layoutSubtreeIfNeeded()
        let window = try #require(held.window)
        // That what it says can be read here at all.
        window.message = "before"
        host.layoutSubtreeIfNeeded()
        try #require(held.window?.message == "before")
        window.message = nil

        let reset = try #require(window.definitionActions(at: Self.key)?.resetTiming)
        reset()
        await Task.yield()
        MainThread.keepBusy()
        for _ in 0..<400 where model.circuitQuestion == nil { try await Task.sleep(for: .milliseconds(25)) }
        #expect(model.circuitQuestion?.kind == .removal)
        host.layoutSubtreeIfNeeded()
        #expect(held.window?.message == nil)
    }
}

/// A view has the state of a `DynamicProperty` in it kept, and nothing of it drawn.
extension LogbookWindow: DynamicProperty {}

@MainActor private final class HeldWindow {
    var window: LogbookWindow?
}

private struct HeldWindowView: View {
    private var window = LogbookWindow()
    private let held: HeldWindow

    init(held: HeldWindow) { self.held = held }

    var body: some View {
        held.window = window
        // Read here, for the view to be made again with it.
        return Text(window.message ?? "")
    }
}
