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

    /// Fields that were not there after 100 ms failed the test, on a runner that took longer.
    @Test func itWaitsForAFieldThatComesLate() async throws {
        let stage = try await FieldStage(Late(), undo: UndoManager())
        defer { stage.close() }
        #expect(stage.shows == "Old")
        try await stage.type("New")
        #expect(stage.shows == "New" && stage.isEditing)
    }
}
