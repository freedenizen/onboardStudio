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
}
