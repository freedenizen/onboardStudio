import SwiftUI
import Testing

@testable import OnboardStudioApp

/// The window the tests of a field's Undo stand on.
@MainActor
@Suite("The window that holds a field under test (#1060)", .serialized)
struct FieldStageTests {
    private struct Late: View {
        @State private var words = "Old"
        @State private var isThere = false
        var body: some View {
            VStack { if isThere { TextField("Words", text: $words) } }
                .task {
                    try? await Task.sleep(for: .milliseconds(300))
                    isThere = true
                }
        }
    }

    @MainActor @Observable final class Held { var words = "Old" }
    private struct Plain: View {
        @Bindable var held: Held
        var body: some View { TextField("Words", text: $held.words) }
    }

    /// In the app AppKit tells of typing taken back, and what a field is bound to follows. In a window that was not the
    /// app's key window it did not, and a fault was seen here that the app has not (#1056).
    @Test func typingTakenBackIsToldOfAsInTheApp() async throws {
        let held = Held()
        let stage = try await FieldStage(Plain(held: held), undo: UndoManager())
        defer { stage.close() }
        try await stage.type("New")
        #expect(stage.shows == "New" && held.words == "New")
        try await stage.undo()
        #expect(stage.shows == "Old" && held.words == "Old")
    }

    /// Fields that were not there after 100 ms failed the test, on a runner that took longer.
    @Test func itWaitsForAFieldThatComesLate() async throws {
        let stage = try await FieldStage(Late(), undo: UndoManager())
        defer { stage.close() }
        #expect(stage.shows == "Old")
        try await stage.type("New")
        #expect(stage.shows == "New" && stage.isEditing)
    }

    /// Suites run side by side, and take turns at every `await`: two stages at once would have one's keys and Undo go to
    /// the other's field (#1068).
    @Test func theNextWaitsForThisToClose() async throws {
        let (first, second) = (Held(), Held())
        let stage = try await FieldStage(Plain(held: first), undo: UndoManager())
        let window = NSApp.keyWindow
        let next = Task {
            let stage = try await FieldStage(Plain(held: second), undo: UndoManager())
            defer { stage.close() }
            #expect(NSApp.keyWindow !== window)
            try await stage.type("Next")
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(NSApp.keyWindow === window)
        try await stage.type("New")
        #expect(first.words == "New" && second.words == "Old")
        stage.close()
        try await next.value
        #expect(first.words == "New" && second.words == "Next")
    }

    /// Every window's fields are edited in the one text view. Left with the undo manager of a window that was then freed,
    /// it had the next window's field undone with the last one's document (#1068).
    @Test func aClosedStageLeavesNoUndoToTheNext() async throws {
        let stage = try await FieldStage(Plain(held: Held()), undo: UndoManager())
        try await stage.type("New")
        let editor = try #require(NSApp.keyWindow?.firstResponder as? NSTextView)
        #expect(editor.allowsUndo)
        stage.close()
        #expect(!editor.allowsUndo)
    }

    /// An undo manager does not hold on to what its steps change. One undone once that was gone ended the test process
    /// (#1068).
    @Test func aStepHoldsOnToItsDocument() throws {
        var document: Stepped<Int>? = Stepped(1)
        let undo = try #require(document?.undo)
        weak let held = document
        undo.beginUndoGrouping()
        document?.edit("Change") { $0 = 2 }
        undo.endUndoGrouping()
        document = nil
        try #require(held != nil)
        autoreleasepool {
            undo.undo()
            #expect(held?.value == 1)
            undo.removeAllActions()
        }
        #expect(held == nil)
    }

    /// Closed, it has nothing left to undo.
    @Test func aClosedStageHasNoSteps() async throws {
        let document = Stepped("Old")
        let view = TextField("Words", text: .constant("Old"))
        let stage = try await FieldStage(view, undo: document.undo)
        document.edit("Change") { $0 = "New" }
        try await stage.settle()
        #expect(document.undo.canUndo)
        stage.close()
        #expect(!document.undo.canUndo && !document.undo.canRedo)
    }

    /// An Undo that reaches another document fails the test that sent it.
    @Test func anUndoOfAnotherDocumentIsAFailure() async throws {
        let (document, other) = (Stepped("Old"), Stepped("Other"))
        let stage = try await FieldStage(TextField("Words", text: .constant("Old")), undo: document.undo)
        defer { stage.close() }
        other.edit("Change Another") { $0 = "Changed" }
        document.undo.registerUndo(withTarget: document) { _ in MainActor.assumeIsolated { other.undo.undo() } }
        try await stage.settle()
        try await withKnownIssue {
            try await stage.undo()
        } matching: { issue in
            "\(issue)".contains("another document")
        }
        #expect(other.value == "Other")
    }
}
