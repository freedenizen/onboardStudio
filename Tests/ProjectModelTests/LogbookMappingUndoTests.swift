import Foundation
import Testing

@testable import ProjectModel

/// #932: the Attributes window's Undo at the Logbook's levels is a stack of its own. Whatever else is
/// done in the Logbook, a step of either never writes over what was done after it.
@Suite("Undo of the Logbook's attribute mappings (#932)")
@MainActor struct LogbookMappingUndoTests {
    static let brake = LogbookMappingsTests.brake
    static let speed = LogbookMappingsTests.speed

    /// A Logbook with the mappings' Undo wired to it as the app wires it.
    @MainActor final class Bench {
        let logbook = LogbookMappingsTests.scratch("undo")
        let defaults: UserDefaults
        private let suite: String
        lazy var undo = LogbookMappingUndo { [unowned self] step in
            write { try logbook.takeBack(step, defaults: defaults) }
        }

        init() throws { (defaults, suite) = try LogbookMappingsTests.settings() }

        func close() {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: suite)
        }

        func map(_ place: LogbookMappingPlace, _ rows: [String: AttributeMapping]) {
            change([.init(at: place, rows: rows)])
        }

        func change(_ edits: [LogbookMappingEdit]) {
            if let step = write({ try logbook.changeMappings(edits, defaults: defaults) }) { undo.record(step) }
        }

        private func write(_ body: () throws -> LogbookChange) -> LogbookMappingStep? {
            guard let change = try? body(), !change.isEmpty else { return nil }
            _ = try? logbook.tidyGarage()
            return LogbookMappingStep(change, cars: logbook.cars())
        }

        /// An edit of the Logbook window's, which has another Undo.
        func edit(_ body: (Logbook) throws -> Void) rethrows -> LogbookChange {
            let before = logbook.snapshot()
            try body(logbook)
            return LogbookChange(from: before, to: logbook.snapshot())
        }

        func column(ofCar car: String, _ role: String = LogbookMappingUndoTests.brake) -> String? {
            logbook.mappings(allSessions: .init()).ownTable(ofCar: car)[role].source
        }

        func column(of entry: LogbookEntry, _ role: String = LogbookMappingUndoTests.brake) -> String? {
            logbook.entry(id: entry.id)?.ownMapping[role].source
        }
    }

    static func from(_ column: String) -> AttributeMapping { AttributeMapping(source: column) }

    @Test func eachChangeIsOneNamedStepBackAndForward() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        let manager = bench.undo.manager
        #expect(!manager.canUndo)
        // One after another, with no turn of the run loop between them.
        bench.map(.car("Red"), [Self.brake: Self.from("first")])
        bench.map(.car("Red"), [Self.brake: Self.from("second")])
        bench.map(.session(entry.id), [Self.brake: Self.from("own")])
        bench.map(.allSessions, [Self.brake: Self.from("all")])
        #expect(manager.undoActionName == LogbookEditName.changingMapping)

        manager.undo()
        #expect(AttributeMappingTable.inSettings(bench.defaults).isEmpty)
        manager.undo()
        #expect(bench.column(of: entry) == nil)
        #expect(bench.column(ofCar: "Red") == "second")
        manager.undo()
        #expect(bench.column(ofCar: "Red") == "first")
        #expect(manager.redoActionName == LogbookEditName.changingMapping)
        manager.redo()
        #expect(bench.column(ofCar: "Red") == "second")
        manager.undo()
        manager.undo()
        #expect(bench.column(ofCar: "Red") == nil)
        #expect(!manager.canUndo)
        for _ in 0..<4 { manager.redo() }
        #expect(bench.column(ofCar: "Red") == "second" && bench.column(of: entry) == "own")
        #expect(AttributeMappingTable.inSettings(bench.defaults)[Self.brake].source == "all")
        #expect(!manager.canRedo)
    }

    @Test func aMoveIsTakenBackWhole() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        bench.map(.session(entry.id), [Self.brake: Self.from("own")])
        bench.change([
            .init(at: .session(entry.id), rows: [Self.brake: AttributeMapping()]),
            .init(at: .car("Red"), rows: [Self.brake: Self.from("own")]),
        ])
        #expect(bench.column(of: entry) == nil && bench.column(ofCar: "Red") == "own")
        bench.undo.manager.undo()
        #expect(bench.column(of: entry) == "own" && bench.column(ofCar: "Red") == nil)
    }

    /// Notes, other cars and other rows written since are not a mapping's to take back, and a row
    /// written since is not what the step left.
    @Test func aStepLeavesWhatWasDoneAfterIt() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        bench.map(.car("Red"), [Self.brake: Self.from("step")])
        bench.map(.session(entry.id), [Self.brake: Self.from("step"), Self.speed: Self.from("step")])

        try bench.logbook.saveNotes("New pads", forCar: "Red")
        try bench.logbook.addToGarage("Blue")
        try bench.logbook.saveNotes("Loan", forCar: "Blue")
        var noted = try #require(bench.logbook.entry(id: entry.id))
        noted.notes = "Wet"
        noted.ownMapping[Self.speed] = Self.from("since")
        try bench.logbook.save(noted)

        bench.undo.manager.undo()
        let now = try #require(bench.logbook.entry(id: entry.id))
        #expect(now.notes == "Wet")
        #expect(now.ownMapping[Self.brake].isAutomatic)
        #expect(now.ownMapping[Self.speed].source == "since")
        bench.undo.manager.undo()
        #expect(bench.column(ofCar: "Red") == nil)
        #expect(Garage.car(named: "Red", in: bench.logbook.cars())?.notes == "New pads")
        #expect(Garage.car(named: "Blue", in: bench.logbook.cars())?.notes == "Loan")
        // And Redo puts back only what Undo took.
        bench.undo.manager.redo()
        bench.undo.manager.redo()
        #expect(bench.column(of: entry) == "step" && bench.column(of: entry, Self.speed) == "since")
    }

    @Test func aStepFollowsARenamedCarAndNotOneThatIsNoMore() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Blue")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
            try bench.logbook.addToGarage(car)
        }
        bench.map(.car("Red"), [Self.brake: Self.from("one")])
        bench.map(.car("Red"), [Self.brake: AttributeMapping()])
        try bench.logbook.renameCar("Red", to: "Rosso")
        bench.undo.manager.undo()
        #expect(bench.column(ofCar: "Rosso") == "one")
        #expect(bench.logbook.cars().map(\.name).sorted() == ["Blue", "Rosso"])
        bench.undo.manager.redo()
        // Made one with Blue: clearing its row is nothing to take back from Blue, nor brings Red back.
        try bench.logbook.renameCar("Rosso", to: "Blue")
        bench.undo.manager.undo()
        #expect(bench.logbook.cars().map(\.name) == ["Blue"])
        #expect(bench.column(ofCar: "Blue") == nil)
    }

    /// A car kept for its mapping alone leaves the garage with the last row, and comes back with it.
    @Test func aCarTidiedAwayWithItsLastRowComesBackWithIt() throws {
        let bench = try Bench()
        defer { bench.close() }
        bench.map(.car("Spare"), [Self.brake: Self.from("one")])
        #expect(bench.logbook.cars().map(\.name) == ["Spare"])
        bench.map(.car("Spare"), [Self.brake: AttributeMapping()])
        #expect(bench.logbook.cars().isEmpty)
        bench.undo.manager.undo()
        #expect(bench.column(ofCar: "Spare") == "one")
        bench.undo.manager.undo()
        #expect(bench.logbook.cars().isEmpty)
    }

    @Test func aStepOfASessionTakenOutDoesNothing() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a")
        try bench.logbook.save(entry)
        bench.map(.session(entry.id), [Self.brake: Self.from("own")])
        try bench.logbook.remove(id: entry.id)
        bench.undo.manager.undo()
        #expect(bench.logbook.entries().isEmpty)
    }

    /// The Logbook window's own Undo, on its own stack, writes whole sessions and the garage.
    @Test func anEditOfTheLogbookTakenBackLeavesTheMappingsMadeSince() throws {
        let bench = try Bench()
        defer { bench.close() }
        var entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        try bench.logbook.addToGarage("Red")
        let edit = try bench.edit { logbook in
            entry.notes = "Wet"
            try logbook.save(entry)
            try logbook.renameCar("Red", to: "Rosso")
        }
        bench.map(.car("Rosso"), [Self.brake: Self.from("since")])
        bench.map(.session(entry.id), [Self.brake: Self.from("since")])
        bench.map(.car("Spare"), [Self.brake: Self.from("since")])

        try bench.logbook.apply(edit.reversed)
        let now = try #require(bench.logbook.entry(id: entry.id))
        #expect(now.notes.isEmpty && now.car == "Red")
        #expect(now.ownMapping[Self.brake].source == "since")
        #expect(bench.column(ofCar: "Red") == "since" && bench.column(ofCar: "Spare") == "since")
        #expect(bench.logbook.cars().count == 2)
        // The mappings' Undo still finds them.
        for _ in 0..<3 { bench.undo.manager.undo() }
        #expect(bench.column(of: entry) == nil && bench.column(ofCar: "Red") == nil)
    }

    @Test func twoCarsMadeOneAndPartedAgainKeepWhatWasMappedBetween() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Blue")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
        }
        bench.map(.car("Red"), [Self.brake: Self.from("red")])
        bench.map(.car("Blue"), [Self.speed: Self.from("blue")])
        let merge = try bench.edit { try $0.renameCar("Red", to: "Blue") }
        #expect(bench.column(ofCar: "Blue") == "red")
        bench.map(.car("Blue"), [Self.speed: Self.from("since")])
        try bench.logbook.apply(merge.reversed)
        #expect(bench.column(ofCar: "Red") == "red")
        #expect(bench.column(ofCar: "Blue") == nil, "it had that from the other")
        #expect(bench.column(ofCar: "Blue", Self.speed) == "since")
    }
}
