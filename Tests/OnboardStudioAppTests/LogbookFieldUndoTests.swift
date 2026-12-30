import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// The same in the fields of a session, a plan and the Attributes window, which keep a draft of their own (#1052).
@MainActor
@Suite("Undo in a Logbook field being edited (#1052)", .serialized)
struct LogbookFieldUndoTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    /// "New" typed and Return, then the words changed from elsewhere; `path` is where they are kept.
    private func expectStepsOfTheDocument<Value>(
        _ document: Stepped<Value>, _ path: WritableKeyPath<Value, String>, _ view: some View, field: Int = 0,
        at location: SourceLocation = #_sourceLocation
    ) async throws {
        let stage = try await FieldStage(view, undo: document.undo, field: field)
        defer { stage.close() }
        func expect(_ words: String, _ undo: String) {
            #expect(document.value[keyPath: path] == words, sourceLocation: location)
            #expect(stage.shows == words && stage.undoTitle == undo, sourceLocation: location)
        }
        // Typed and taken back: not written with Return.
        try await stage.type("No")
        try await stage.undo()
        try await stage.pressReturn()
        expect("Old", "–")
        try await stage.type("New")
        try await stage.pressReturn()
        expect("New", "Undo Type")
        document.edit("Change") { $0[keyPath: path] = "Other" }
        try await stage.settle()
        expect("Other", "Undo Change")
        try await stage.undo()
        expect("New", "Undo Type")
        try await stage.undo()
        expect("Old", "–")
        try await stage.leave()
        expect("Old", "–")
        #expect(document.edits == ["Type", "Change"], sourceLocation: location)
    }

    private static func entry(_ change: (inout LogbookEntry) -> Void = { _ in }) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/gps.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        change(&entry)
        return entry
    }

    private struct CarFields: View {
        let document: Stepped<LogbookEntry>
        var body: some View {
            Grid {
                SessionCarFields(entry: document.value, knownCars: []) { new in document.edit("Type") { $0 = new } }
            }
        }
    }

    @Test func aSessionsCarAndDriver() async throws {
        let entry = Self.entry {
            $0.car = "Old"
            $0.driver = "Old"
        }
        let (car, driver) = (Stepped(entry), Stepped(entry))
        try await expectStepsOfTheDocument(car, \.car, CarFields(document: car))
        try await expectStepsOfTheDocument(driver, \.driver, CarFields(document: driver), field: 1)
    }

    private struct CourseField: View {
        let document: Stepped<CourseTag>
        var body: some View {
            Grid {
                SessionCourseField(
                    entry: LogbookFieldUndoTests.entry(), course: document.value, otherCourses: [],
                    rename: { new in document.edit("Type") { $0.name = new } }, join: { _ in }, separate: {})
            }
        }
    }

    @Test func aSessionsCourse() async throws {
        let course = Stepped(CourseTag(name: "Old"))
        try await expectStepsOfTheDocument(course, \.name, CourseField(document: course))
    }

    private struct Experiment: View {
        let document: Stepped<PlannedExperiment>
        var body: some View {
            ExperimentRow(
                experiment: document.value, number: 1, commit: { new in document.edit("Type") { $0.text = new } },
                remove: {})
        }
    }

    @Test func aThingToTry() async throws {
        let experiment = Stepped(PlannedExperiment(cornerLabel: "3", text: "Old"))
        try await expectStepsOfTheDocument(experiment, \.text, Experiment(document: experiment))
    }

    private struct Column: View {
        let document: Stepped<String>
        @FocusState private var focus: AttributeFocus?
        var body: some View {
            SourceColumnField(
                pinned: document.value, automatic: nil, columns: ["one"], identifier: "column",
                accessibilityName: "Speed", focus: $focus, focusValue: .source("speed")
            ) { new in document.edit("Type") { $0 = new ?? "" } }
        }
    }

    @Test func anAttributesColumn() async throws {
        let column = Stepped("Old")
        try await expectStepsOfTheDocument(column, \.self, Column(document: column))
    }

    private struct Configuration: View {
        let document: Stepped<LogbookEntry>
        var body: some View { Grid { SessionConfigurationField(entry: document.value, known: []) } }
    }

    /// What is typed here goes to the app's own Logbook, so this one is only changed from elsewhere.
    @Test func aSessionsConfiguration() async throws {
        let entry = Self.entry {
            $0.trackName = "Somewhere"
            $0.configuration = "Old"
        }
        let document = Stepped(entry)
        let stage = try await FieldStage(Configuration(document: document), undo: document.undo)
        defer { stage.close() }
        document.edit("Change") { $0.configuration = "Other" }
        try await stage.settle()
        #expect(stage.shows == "Other" && stage.undoTitle == "Undo Change")
        try await stage.undo()
        #expect(stage.shows == "Old" && stage.undoTitle == "–" && stage.redoTitle == "Redo Change")
    }
}
