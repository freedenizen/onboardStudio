import AppKit
import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// Edit ▸ Undo with the keyboard in a field that writes what is typed on Return (#1052).
@MainActor
@Suite("Undo in a field being edited (#1052)", .serialized)
struct FieldUndoTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    struct Values: Equatable, Sendable {
        var number = 1.0
        var optional: Double? = 1
        var text = "1"
    }
    typealias Document = Stepped<Values>

    /// Every inspector field that keeps a draft, each showing "1" to begin with.
    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case number, slider, optional, text, lines
        var testDescription: String { rawValue }

        @MainActor func value(in document: Document) -> String {
            switch self {
            case .number, .slider: document.value.number.formatted()
            case .optional: document.value.optional?.formatted() ?? ""
            case .text, .lines: document.value.text
            }
        }

        func set(_ new: String, in values: inout Values) {
            switch self {
            case .number, .slider: values.number = Double(new) ?? .nan
            case .optional: values.optional = Double(new)
            case .text, .lines: values.text = new
            }
        }

        @MainActor func view(of document: Document) -> AnyView {
            func binding<Part>(_ path: WritableKeyPath<Values, Part>) -> Binding<Part> {
                Binding(
                    get: { document.value[keyPath: path] },
                    set: { new in document.edit("Change Start Position") { $0[keyPath: path] = new } })
            }
            return switch self {
            case .number: AnyView(NumberField("Start", value: binding(\.number)))
            case .slider: AnyView(SliderField("Start", value: binding(\.number), in: -100...100, step: 1))
            case .optional: AnyView(OptionalNumberField("Start", value: binding(\.optional), placeholder: "None"))
            case .text: AnyView(CommittingTextField("Start", text: binding(\.text)))
            case .lines: AnyView(CommittingTextField("Start", text: binding(\.text), axis: .vertical))
            }
        }
    }

    private func stage(_ kind: Kind) async throws -> (Document, FieldStage) {
        let document = Document(Values())
        return (document, try await FieldStage(Form { kind.view(of: document) }, undo: document.undo))
    }

    /// The steps of the issue: 5 typed and Return, then the file lined up from elsewhere.
    @Test(arguments: Kind.allCases) func anEditMadeElsewhereIsWhatUndoTakesBack(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        func expect(_ value: String, undo: String, redo: String, at location: SourceLocation = #_sourceLocation) {
            #expect(kind.value(in: document) == value, sourceLocation: location)
            #expect(stage.shows == value, sourceLocation: location)
            #expect(stage.undoTitle == undo, sourceLocation: location)
            #expect(stage.redoTitle == redo, sourceLocation: location)
        }
        let (typed, linedUp) = ("Undo Change Start Position", "Undo Line Up Data File")
        try await stage.type("5")
        try await stage.pressReturn()
        #expect(stage.isEditing)
        expect("5", undo: typed, redo: "–")
        document.edit("Line Up Data File") { kind.set("-17", in: &$0) }
        try await stage.settle()
        expect("-17", undo: linedUp, redo: "–")
        try await stage.undo()
        expect("5", undo: typed, redo: "Redo Line Up Data File")
        try await stage.undo()
        expect("1", undo: "–", redo: "Redo Change Start Position")
        try await stage.redo()
        expect("5", undo: typed, redo: "Redo Line Up Data File")
        try await stage.redo()
        expect("-17", undo: linedUp, redo: "–")
        #expect(stage.isEditing)
        try await stage.leave()
        expect("-17", undo: linedUp, redo: "–")
        #expect(document.edits == ["Change Start Position", "Line Up Data File"])
    }

    @Test(arguments: Kind.allCases, [true, false])
    func whatIsTypedIsOneStep(_ kind: Kind, withReturn: Bool) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type("25")
        #expect(document.edits.isEmpty)
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect(kind.value(in: document) == "25" && stage.shows == "25")
        #expect(document.edits == ["Change Start Position"])
        #expect(stage.undoTitle == "Undo Change Start Position")
        try await stage.undo()
        #expect(kind.value(in: document) == "1" && stage.shows == "1" && stage.undoTitle == "–")
    }

    /// Before Return ⌘Z is the field's, as in any Mac field; and with the typing taken back, nothing is typed.
    @Test(arguments: Kind.allCases) func undoWhileTypingTakesBackTheTyping(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type("25")
        #expect(stage.undoTitle == "Undo Typing")
        try await stage.undo()
        #expect(stage.shows == "1" && kind.value(in: document) == "1" && stage.isEditing)
        try await stage.redo()
        #expect(stage.shows == "25" && kind.value(in: document) == "1")
        try await stage.undo()
        document.edit("Line Up Data File") { kind.set("-17", in: &$0) }
        try await stage.settle()
        #expect(stage.shows == "-17" && stage.undoTitle == "Undo Line Up Data File")
        try await stage.leave()
        #expect(stage.shows == "-17" && kind.value(in: document) == "-17")
        #expect(document.edits == ["Line Up Data File"])
    }

    /// The field was not told of its own undo: it showed 1, and wrote the 25 taken back.
    @Test(arguments: Kind.allCases, [true, false])
    func typingTakenBackIsNotWritten(_ kind: Kind, withReturn: Bool) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type("25")
        try await stage.undo()
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect(kind.value(in: document) == "1" && stage.shows == "1" && document.edits.isEmpty)
    }

    /// Words being typed stay while the value changes under them, and are the next step.
    @Test(arguments: Kind.allCases) func whatIsBeingTypedStaysWhenTheValueChanges(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type("25")
        document.edit("Line Up Data File") { kind.set("-17", in: &$0) }
        try await stage.settle()
        #expect(stage.shows == "25" && stage.undoTitle == "Undo Typing")
        try await stage.pressReturn()
        #expect(kind.value(in: document) == "25" && stage.undoTitle == "Undo Change Start Position")
        try await stage.undo()
        #expect(kind.value(in: document) == "-17" && stage.shows == "-17")
        #expect(stage.undoTitle == "Undo Line Up Data File")
    }

    @Test(arguments: Kind.allCases) func escapePutsTheValueBack(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type("25")
        try await stage.press(.escape)
        #expect(stage.shows == "1" && !stage.isEditing && stage.undoTitle == "–")
        #expect(document.edits.isEmpty)
    }

    /// ↑ and ↓ write a value nobody typed too: each press is the step Undo names, and takes back.
    @Test(arguments: [Kind.number, .slider]) func theArrowsStepTheNumber(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.press(.up)
        try await stage.press(.up)
        try await stage.press(.down)
        #expect(document.value.number == 2 && stage.shows == "2" && document.edits.count == 3)
        #expect(stage.undoTitle == "Undo Change Start Position")
        try await stage.undo()
        #expect(document.value.number == 3 && stage.shows == "3")
        // From what is typed, which goes into the same step.
        try await stage.type("40")
        try await stage.press(.up)
        #expect(document.value.number == 41 && stage.shows == "41" && document.edits.count == 4)
        #expect(stage.undoTitle == "Undo Change Start Position")
        try await stage.undo()
        #expect(document.value.number == 3 && stage.shows == "3")
        try await stage.leave()
        #expect(document.value.number == 3 && stage.shows == "3")
    }

    /// More than the field takes is held to its range, which is not typed either.
    @Test func aNumberHeldToItsRangeIsOneStep() async throws {
        let (document, stage) = try await stage(.slider)
        defer { stage.close() }
        try await stage.type("250")
        try await stage.pressReturn()
        #expect(document.value.number == 100 && stage.shows == "100")
        #expect(stage.undoTitle == "Undo Change Start Position")
        try await stage.undo()
        #expect(document.value.number == 1 && stage.shows == "1" && stage.undoTitle == "–")
    }

    @MainActor @Observable final class Held { var values = [1.0] }

    /// In a sheet, which writes each digit and is no edit yet (`LoggerByHandSheet`).
    @Test func aFieldThatFollowsTypingLosesNothingTyped() async throws {
        let (held, undo) = (Held(), UndoManager())
        let view = NumberField(
            "Offset", value: Binding(get: { held.values.last ?? 0 }, set: { held.values.append($0) }),
            followsTyping: true)
        let stage = try await FieldStage(Form { view }, undo: undo)
        defer { stage.close() }
        try await stage.type("95.5")
        #expect(held.values == [1, 9, 95, 95.5] && stage.shows == "95.5" && stage.undoTitle == "Undo Typing")
        try await stage.undo()
        #expect(held.values.last == 1 && stage.shows == "1", "\(held.values) \(stage.shows)")
        try await stage.type("20")
        held.values.append(21)
        try await stage.settle()
        #expect(stage.shows == "21" && stage.undoTitle == "–")
        try await stage.leave()
        #expect(held.values.last == 21 && stage.shows == "21")
    }
}
