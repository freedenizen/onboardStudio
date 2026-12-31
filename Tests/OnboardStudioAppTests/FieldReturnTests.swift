import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// Return in a field, once something else of what the field writes has changed under it (#1058). `CommittingTextField` is
/// in `ConditionsFieldUndoTests`.
@MainActor
@Suite("Return in a field keeps the rest (#1058)", .serialized)
struct FieldReturnTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    private struct SessionFields: View {
        let document: Stepped<LogbookEntry>
        var body: some View {
            Grid {
                SessionCarFields(entry: document.value, knownCars: []) { new in document.edit("Type") { $0 = new } }
            }
        }
    }

    /// The car, then the driver.
    @Test(arguments: [0, 1], [true, false])
    func aSessionsCarAndDriver(_ field: Int, withReturn: Bool) async throws {
        let document = Stepped(
            LogbookEntry(
                file: .init(path: "/nowhere/gps.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil))
        let stage = try await FieldStage(SessionFields(document: document), undo: document.undo, field: field)
        defer { stage.close() }
        try await stage.type("New")
        document.edit("Change Conditions") { $0.conditions.weather = .sunny }
        try await stage.settle()
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect((field == 0 ? document.value.car : document.value.driver) == "New")
        #expect(document.value.conditions.weather == .sunny)
        #expect(document.edits == ["Change Conditions", "Type"])
    }

    /// Writes a copy of the plan it was drawn with, as the circuit's card does.
    private struct PlanLines: View {
        let plan: [PlannedExperiment]
        let write: ([PlannedExperiment]) -> Void
        var body: some View {
            ForEach(Array(plan.enumerated()), id: \.element.id) { index, line in
                ExperimentRow(experiment: line, number: index + 1) { text in
                    var new = plan
                    new[index].text = text
                    write(new)
                } remove: {
                }
            }
        }
    }

    private struct Plan: View {
        let document: Stepped<[PlannedExperiment]>
        var body: some View {
            VStack { PlanLines(plan: document.value) { new in document.edit("Edit Plan") { $0 = new } } }
        }
    }

    @Test(arguments: [true, false])
    func aLineOfAPlan(withReturn: Bool) async throws {
        let document = Stepped([PlannedExperiment(cornerLabel: "3", text: "Old")])
        let stage = try await FieldStage(Plan(document: document), undo: document.undo)
        defer { stage.close() }
        try await stage.type("New")
        document.edit("Add to Plan") { $0.append(PlannedExperiment(cornerLabel: "", text: "")) }
        try await stage.settle()
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect(document.value.map(\.text) == ["New", ""])
        #expect(document.edits == ["Add to Plan", "Edit Plan"])
    }

    struct Values: Equatable, Sendable {
        var number = 1.0
        var optional: Double? = 1
        var isOn = false
    }

    /// Writes a copy of all the values it was drawn with, as an object's inspector does.
    private struct Inspector: View {
        let kind: FieldUndoTests.Kind
        let values: Values
        let write: (Values) -> Void

        private func field<Part>(_ path: WritableKeyPath<Values, Part>) -> Binding<Part> {
            Binding(
                get: { values[keyPath: path] },
                set: { part in
                    var new = values
                    new[keyPath: path] = part
                    write(new)
                })
        }

        var body: some View {
            switch kind {
            case .slider: SliderField("Sweep", value: field(\.number), in: 0...360, step: 1)
            case .optional: OptionalNumberField("Sweep", value: field(\.optional), placeholder: "None")
            default: NumberField("Sweep", value: field(\.number))
            }
        }
    }

    private struct Object: View {
        let kind: FieldUndoTests.Kind
        let document: Stepped<Values>
        var body: some View {
            Form { Inspector(kind: kind, values: document.value) { new in document.edit("Type") { $0 = new } } }
        }
    }

    @Test(arguments: [FieldUndoTests.Kind.number, .slider, .optional], [true, false])
    func aNumberOfAnObject(_ kind: FieldUndoTests.Kind, withReturn: Bool) async throws {
        let document = Stepped(Values())
        let stage = try await FieldStage(Object(kind: kind, document: document), undo: document.undo)
        defer { stage.close() }
        try await stage.type("25")
        document.edit("Change Direction") { $0.isOn = true }
        try await stage.settle()
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect((kind == .optional ? document.value.optional : document.value.number) == 25)
        #expect(document.value.isOn)
        #expect(document.edits == ["Change Direction", "Type"])
    }

    /// The default button of a sheet answers the same Return, and reads what was typed.
    @Test(arguments: FieldUndoTests.Kind.allCases)
    func whatIsTypedIsWrittenAtOnce(_ kind: FieldUndoTests.Kind) async throws {
        let document = FieldUndoTests.Document(FieldUndoTests.Values())
        let stage = try await FieldStage(Form { kind.view(of: document) }, undo: document.undo)
        defer { stage.close() }
        try await stage.type("25")
        try #require(NSApp.keyWindow?.firstResponder as? NSTextView).insertNewline(nil)
        #expect(kind.value(in: document) == "25")
        try await stage.settle()
    }
}
