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
}
