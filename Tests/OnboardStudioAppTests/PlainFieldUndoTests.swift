import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// ⌘Z in a field bound to a view's state, as in a sheet: SwiftUI was not told, and what was taken back was used (#1056).
@MainActor
@Suite("Undo in a plain text field (#1056)", .serialized)
struct PlainFieldUndoTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    @MainActor @Observable final class Held {
        var text = "1"
        var number = 1.0
        /// What the view wrote, by Return or its own doing.
        @ObservationIgnored var written: [String] = []
        /// What the field is bound to, whichever it is.
        func value(_ kind: Kind) -> String { kind == .number ? number.formatted() : text }
    }

    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case line, lines, number, editor
        var testDescription: String { rawValue }

        @MainActor func view(of held: Held) -> AnyView {
            @Bindable var held = held
            return switch self {
            case .line: AnyView(Form { TextField("Name", text: $held.text).fieldUndo() })
            case .lines: AnyView(Form { TextField("Name", text: $held.text, axis: .vertical).fieldUndo() })
            case .number: AnyView(Form { TextField("Name", value: $held.number, format: .number).fieldUndo() })
            case .editor: AnyView(TextEditor(text: $held.text).fieldUndo())
            }
        }
    }

    @Test(arguments: Kind.allCases) func theValueFollowsUndoAndRedo(_ kind: Kind) async throws {
        let held = Held()
        let stage = try await FieldStage(kind.view(of: held), undo: UndoManager())
        defer { stage.close() }
        try await stage.type("25")
        #expect(stage.shows == "25" && held.value(kind) == "25" && stage.undoTitle == "Undo Typing")
        try await stage.undo()
        #expect(stage.shows == "1" && held.value(kind) == "1" && stage.isEditing && stage.undoTitle == "–")
        try await stage.redo()
        #expect(stage.shows == "25" && held.value(kind) == "25")
        try await stage.undo()
        try await stage.leave()
        #expect(stage.shows == "1" && held.value(kind) == "1")
    }

    /// "New" typed over what the app's own `view` shows, taken back, and Return.
    private func typeTakeBackAndReturn(_ view: some View, field: Int = 0, showing old: String) async throws {
        let stage = try await FieldStage(view, undo: UndoManager(), field: field)
        defer { stage.close() }
        #expect(stage.shows == old)
        try await stage.type("90")
        #expect(stage.shows == "90")
        try await stage.undo()
        #expect(stage.shows == old)
        try await stage.pressReturn()
    }

    @Test func aCarIsNotRenamed() async throws {
        let held = Held()
        let unused = Garage.summary(of: "Old", entries: [], days: [])
        let sheet = CarRenameSheet(name: "Old", summary: unused, knownCars: []) { held.written.append($0) }
        try await typeTakeBackAndReturn(sheet, showing: "Old")
        #expect(held.written.isEmpty)
    }

    /// One name typed over another, and the second taken back: the first is the one used.
    @Test func aCarTakesTheNameUndoLeavesInTheField() async throws {
        let held = Held()
        let unused = Garage.summary(of: "Old", entries: [], days: [])
        let sheet = CarRenameSheet(name: "Old", summary: unused, knownCars: []) { held.written.append($0) }
        let stage = try await FieldStage(sheet, undo: UndoManager())
        defer { stage.close() }
        try await stage.type("Roadster")
        try await stage.type("Wagon")
        try await stage.undo()
        #expect(stage.shows == "Roadster")
        try await stage.pressReturn()
        #expect(held.written == ["Roadster"])
    }

    @Test func aTemplateKeepsItsName() async throws {
        let held = Held()
        let popover = RenameTemplatePopover(name: "Old", rename: { held.written.append($0) }, cancel: {})
        try await typeTakeBackAndReturn(popover, showing: "Old")
        #expect(held.written == ["Old"])
    }

    @Test func aGoalIsNotAdded() async throws {
        let held = Held()
        let editor = GoalEditor(circuitKey: "x", corners: [], cars: [], best: nil, speed: .mph) { _ in
            held.written.append("goal")
        }
        try await typeTakeBackAndReturn(editor, showing: "")
        #expect(held.written.isEmpty)
    }

    @Test func anImportsDaysKeepTheirCar() async throws {
        let held = Held()
        @Bindable var bound = held
        let field = ImportCarField(
            days: [TrackDay(date: Date(timeIntervalSince1970: 0))], knownCars: [], car: $bound.text, carSet: nil,
            set: { held.written.append(held.text) })
        try await typeTakeBackAndReturn(field, showing: "1")
        #expect(held.text == "1" && held.written == ["1"])
    }

    @MainActor @Observable final class Setup {
        var texts: [SetupItem: String] = [.coldPressure(.frontLeft): "30"]
        var tyres = "Old"
        var unit = ""
    }

    @Test func aSetupSheetsValues() async throws {
        let setup = Setup()
        @Bindable var bound = setup
        let section = SetupTyresSection(
            texts: $bound.texts, tyres: $bound.tyres, pressureChoice: $bound.unit, units: .following(imperial: true))
        try await typeTakeBackAndReturn(section, showing: "Old")
        try await typeTakeBackAndReturn(section, field: 1, showing: "30")
        #expect(setup.tyres == "Old" && setup.texts[.coldPressure(.frontLeft)] == "30")
    }
}
