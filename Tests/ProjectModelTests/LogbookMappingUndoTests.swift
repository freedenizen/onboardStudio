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

    /// A press of ⌘Z does something: steps of a session taken out, of a car made one with another and of
    /// a row written since are passed over, and leave nothing in Redo.
    @Test func undoPassesOverStepsNothingIsLeftOf() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        try bench.logbook.save(LogbookMappingsTests.entry("b", car: "Blue"))
        let manager = bench.undo.manager
        bench.map(.allSessions, [Self.speed: Self.from("all")])
        bench.map(.allSessions, [Self.brake: Self.from("all")])
        bench.map(.session(entry.id), [Self.brake: Self.from("own")])
        bench.map(.car("Red"), [Self.brake: Self.from("red")])
        bench.map(.car("Red"), [Self.brake: AttributeMapping()])
        bench.map(.allSessions, [Self.brake: Self.from("last")])
        manager.undo()
        #expect(manager.canRedo)
        try bench.logbook.remove(id: entry.id)
        try bench.logbook.addToGarage("Blue")
        try bench.logbook.renameCar("Red", to: "Blue")

        manager.undo()
        #expect(AttributeMappingTable.inSettings(bench.defaults)[Self.brake].isAutomatic)
        #expect(AttributeMappingTable.inSettings(bench.defaults)[Self.speed].source == "all")
        #expect(bench.logbook.entries().count == 1)
        // The one step that did something, then the one taken back before it.
        manager.redo()
        #expect(AttributeMappingTable.inSettings(bench.defaults)[Self.brake].source == "all")
        manager.redo()
        #expect(AttributeMappingTable.inSettings(bench.defaults)[Self.brake].source == "last")
        #expect(!manager.canRedo)
    }

    @Test func undoWithNothingLeftToTakeBackLeavesNoRedo() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a")
        try bench.logbook.save(entry)
        for column in ["one", "two"] { bench.map(.session(entry.id), [Self.brake: Self.from(column)]) }
        try bench.logbook.remove(id: entry.id)
        bench.undo.manager.undo()
        #expect(bench.logbook.entries().isEmpty)
        #expect(!bench.undo.manager.canUndo && !bench.undo.manager.canRedo)
    }

    /// A Logbook that cannot be written is no reason to try every step there is.
    @Test func aStepThatCannotBeWrittenStopsThere() {
        struct Full: Error {}
        var tries = 0
        let undo = LogbookMappingUndo { _ in
            tries += 1
            throw Full()
        }
        let empty = LogbookChange.Snapshot(entries: [], days: [], cars: [])
        var step = LogbookMappingStep(LogbookChange(from: empty, to: empty), cars: [])
        step.rows = [
            .init(level: .allSessions, role: Self.brake, before: AttributeMapping(), after: Self.from("a"))
        ]
        for _ in 0..<2 { undo.record(step) }
        undo.manager.undo()
        #expect(tries == 1 && undo.manager.canUndo)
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

}

// MARK: - Two cars made one

extension LogbookMappingUndoTests {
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

    /// Redo makes the two one with what each has by then, and leaves no car behind.
    @Test func twoCarsMadeOneAgainKeepWhatWasMappedWhileTheyWereTwo() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Blue")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
            try bench.logbook.addToGarage(car)
        }
        let before = bench.logbook.snapshot()
        let name = try bench.logbook.renameCar("Red", to: "Blue")
        let merge = LogbookChange(
            from: before, to: bench.logbook.snapshot(), renaming: Garage.renaming("Red", to: name, in: before))
        let undone = try bench.logbook.apply(merge.reversed)
        #expect(bench.logbook.cars().count == 2)
        bench.map(.car("Red"), [Self.brake: Self.from("red"), Self.speed: Self.from("red")])
        bench.map(.car("Blue"), [Self.speed: Self.from("blue")])
        bench.map(.car("Spare"), [Self.speed: Self.from("spare")])

        let again = try bench.logbook.apply(undone.reversed)
        #expect(bench.logbook.cars().map(\.name).sorted() == ["Blue", "Spare"])
        #expect(bench.column(ofCar: "Blue") == "red" && bench.column(ofCar: "Blue", Self.speed) == "blue")
        // And Undo parts them with their own.
        try bench.logbook.apply(again.reversed)
        #expect(bench.column(ofCar: "Red") == "red" && bench.column(ofCar: "Red", Self.speed) == "red")
        #expect(bench.column(ofCar: "Blue") == nil && bench.column(ofCar: "Blue", Self.speed) == "blue")
        #expect(bench.column(ofCar: "Spare", Self.speed) == "spare")
    }

    /// The same for a car that had no record in the garage when it was renamed (#990), as one named on sessions alone
    /// has none: it gets one with its first mapping, and Redo has to find that.
    @Test func aCarGivenARecordAfterTheMergeWasTakenBackIsMadeOneWithIt() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Blue")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
        }
        try bench.logbook.addToGarage("Blue")
        let before = bench.logbook.snapshot()
        let name = try bench.logbook.renameCar("Red", to: "Blue")
        let merge = LogbookChange(
            from: before, to: bench.logbook.snapshot(), renaming: Garage.renaming("Red", to: name, in: before))
        try #require(merge.garage == nil && merge.renaming?.madeOne == true)
        let undone = try bench.logbook.apply(merge.reversed)
        bench.map(.car("Red"), [Self.brake: Self.from("red"), Self.speed: Self.from("red")])
        bench.map(.car("Blue"), [Self.speed: Self.from("blue")])
        #expect(bench.logbook.cars().map(\.name).sorted() == ["Blue", "Red"])

        let again = try bench.logbook.apply(undone.reversed)
        #expect(bench.logbook.entries().allSatisfy { $0.car == "Blue" })
        #expect(bench.logbook.cars().map(\.name) == ["Blue"])
        #expect(bench.column(ofCar: "Blue") == "red" && bench.column(ofCar: "Blue", Self.speed) == "blue")
        // Undo parts them with their own, and Redo makes them one as before.
        let parted = try bench.logbook.apply(again.reversed)
        #expect(bench.column(ofCar: "Red") == "red" && bench.column(ofCar: "Red", Self.speed) == "red")
        #expect(bench.column(ofCar: "Blue") == nil && bench.column(ofCar: "Blue", Self.speed) == "blue")
        try bench.logbook.apply(parted.reversed)
        #expect(bench.logbook.cars().map(\.name) == ["Blue"] && bench.column(ofCar: "Blue") == "red")
    }

    /// With no record made since there is nothing to join, and the garage is left as it is.
    @Test func aCarWithNoRecordIsMadeOneAgainWithoutTouchingTheGarage() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Blue")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
        }
        try bench.logbook.addToGarage("Blue")
        let before = bench.logbook.snapshot()
        let name = try bench.logbook.renameCar("Red", to: "Blue")
        let merge = LogbookChange(
            from: before, to: bench.logbook.snapshot(), renaming: Garage.renaming("Red", to: name, in: before))
        let again = try bench.logbook.apply(try bench.logbook.apply(merge.reversed).reversed)
        #expect(again.garage == nil && bench.logbook.cars() == before.cars)
        #expect(bench.logbook.entries().allSatisfy { $0.car == "Blue" })
    }
}
