import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Who a circuit's definition is owed to, with a file's or the app's line on it and with that taken back (#934).
extension CircuitRetimerTests {
    /// Whose the file is comes with its line and sectors too, beside whose the rest is, and goes back with them.
    @Test func whoseItIsIsNeverLostAndComesWithWhateverIsTaken() async throws {
        defer { files.forget() }
        let entry = try await sessions(1)[0]
        var kept = try #require(definition(of: entry))
        kept.credit = "LapViz, MIT"
        try tracks.save(kept)
        let retimer = retimer()
        var turns = try file(for: entry)
        turns.turnNames = Self.turns
        #expect(await change(retimer, try importing(turns)) == nil)
        #expect(definition(of: entry)?.credit == "LapViz, MIT", "a file that says nothing takes none away")
        var lined = try file(for: entry, line: FileTimingTests.line(at: 60))
        lined.credit = "Someone"
        #expect(await change(retimer, try importing(lined)) == nil)
        await retimer.finished()
        #expect(definition(of: entry)?.credit == "LapViz, MIT; Someone")
        undo.undo()
        await retimer.finished()
        #expect(definition(of: entry)?.credit == "LapViz, MIT" && definition(of: entry)?.turnNames == Self.turns)
        var shipped = lined
        shipped.credit = "The App"
        let builtIn = CircuitChange.usingBuiltIn(shipped, over: definition(of: entry), title: "Test")
        #expect(builtIn?.credit == "The App")
    }

    private struct Shipped {
        let library: TrackLibrary
        let definition: TrackDefinition
        let retimer: CircuitRetimer
    }

    /// A circuit the app ships a definition of, kept as the driver's own whole one with `credit`, and a retimer that has
    /// both.
    private func ownOverShipped(_ entry: LogbookEntry, credit: String) throws -> Shipped {
        var shipped = try file(for: entry, line: FileTimingTests.line(at: 60))
        shipped.credit = "The App"
        let builtIn = files.directory.appending(path: "BuiltIn")
        try TrackLibrary(directory: builtIn).save(shipped)
        let library = TrackLibrary(directory: tracks.directory, builtIn: builtIn)
        var own = shipped
        (own.startFinish, own.credit) = (kept(entry), credit)
        try library.save(own)
        let logbook = logbook
        let retimer = CircuitRetimer(
            writer: LogbookFigureWriter(logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { library }),
            logbook: { logbook }, mappings: { LogbookMappings() }, tracks: { library })
        return Shipped(library: library, definition: shipped, retimer: retimer)
    }

    /// Made the shipped one but for its credit, the driver's definition is only laid over that, whose credit then comes
    /// first. Undo makes it the driver's own again, owed to whom it was and to no one else.
    @Test(arguments: [nil, "Another"]) func whatIsOwedGoesBackWhenAWholeDefinitionWasLaidOverTheShippedOne(
        file credit: String?
    ) async throws {
        defer { files.forget() }
        let entry = try await sessions(2)[0]
        let app = try ownOverShipped(entry, credit: "Someone")
        let (library, shipped, retimer) = (app.library, app.definition, app.retimer)
        let own = try #require(library.definition(id: shipped.id))
        try #require(library.source(of: shipped.id) != .builtIn && own.credit == "Someone")
        var given = shipped
        given.credit = credit
        let change =
            credit == nil
            ? CircuitChange.usingBuiltIn(shipped, over: own, title: "Test")
            : .importing(given, over: own, title: "Test", fresh: given)
        #expect(await self.change(retimer, try #require(change)) == nil)
        await retimer.finished()
        let after = credit.map { "The App; Someone; \($0)" } ?? "The App; Someone"
        for _ in 0..<2 {
            #expect(library.definition(id: shipped.id)?.credit == after && library.source(of: shipped.id) == .builtIn)
            undo.undo()
            await retimer.finished()
            #expect(library.definition(id: shipped.id)?.credit == "Someone")
            #expect(library.definition(id: shipped.id)?.startFinish == own.startFinish)
            undo.redo()
            await retimer.finished()
        }
    }
}
