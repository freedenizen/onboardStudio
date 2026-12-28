import Foundation
import Testing

@testable import ProjectModel

/// #935: how a session's data is worked on as it is read is set for the session or its car, and calculated
/// fields for all sessions too. The fields and columns here are invented.
@Suite("How a session's data is read, by session and by car (#935)")
struct DataProcessingTests {
    static func field(_ name: String, _ expression: String = "speed", _ unit: String = "") -> CalculatedFieldSpec {
        CalculatedFieldSpec(name: name, expression: expression, unit: unit)
    }

    static func entry(_ hash: String, car: String = "", _ processing: DataProcessing = .init()) -> LogbookEntry {
        var entry = LogbookMappingsTests.entry(hash, car: car)
        entry.ownProcessing = processing
        return entry
    }

    /// What a file is read with under `processing`.
    static func settings(_ processing: DataProcessing) -> DataInputSettings {
        var settings = DataInputSettings()
        settings.takeProcessing(processing)
        return settings
    }

    // MARK: - The levels

    @Test func aSessionsOwnComesBeforeItsCarsAndEachSettingIsFilledOnItsOwn() {
        let car = DataProcessing(deriveHeadingFromPosition: false, resampleHertz: 25, smoothingSeconds: 0.5)
        let mappings = LogbookMappings(cars: [Car(name: "Red", processing: car)])
        let own = Self.entry("a", car: " red ", DataProcessing(smoothingSeconds: 2))
        #expect(
            mappings.processing(for: own)
                == DataProcessing(deriveHeadingFromPosition: false, resampleHertz: 25, smoothingSeconds: 2))
        #expect(mappings.processing(for: Self.entry("b", car: "Red")) == car)
        #expect(mappings.processing(for: Self.entry("c", car: "Blue")).isEmpty)
        #expect(mappings.processing(for: Self.entry("d")).isEmpty, "no car named")
        #expect(mappings.ownProcessing(ofCar: "RED") == car && mappings.ownProcessing(ofCar: "Blue").isEmpty)
    }

    @Test func aSessionCanSayAsRecordedAndNotSmoothedOverItsCar() {
        let car = DataProcessing(
            deriveSpeedFromPosition: false, deriveHeadingFromPosition: false, resampleHertz: 25, smoothingSeconds: 1)
        let mappings = LogbookMappings(cars: [Car(name: "Red", processing: car)])
        let own = Self.entry(
            "a", car: "Red",
            DataProcessing(
                deriveSpeedFromPosition: true, deriveHeadingFromPosition: true, resampleHertz: 0, smoothingSeconds: 0))
        #expect(Self.settings(mappings.processing(for: own)) == DataInputSettings())
    }

    @Test func whatNoLevelSetsIsReadAsAFileAlwaysWas() {
        #expect(Self.settings(DataProcessing()) == DataInputSettings())
        let all = DataProcessing(
            deriveSpeedFromPosition: false, deriveHeadingFromPosition: false, resampleHertz: 25,
            smoothingSeconds: 0.4, calculatedFields: [Self.field("kph")])
        #expect(
            Self.settings(all)
                == DataInputSettings(
                    deriveSpeedFromPosition: false, deriveHeadingFromPosition: false, resampleHertz: 25,
                    smoothingSeconds: 0.4, calculatedFields: [Self.field("kph")]))
        // Neither is anything a file can be read with.
        let wrong = Self.settings(DataProcessing(resampleHertz: -5, smoothingSeconds: -1))
        #expect(wrong.resampleHertz == nil && wrong.smoothingSeconds == 0)
    }

    @Test func onlyTheCalculatedFieldsAreSetForAllSessions() {
        let all = DataProcessing(resampleHertz: 50, smoothingSeconds: 3, calculatedFields: [Self.field("kph")])
        let mappings = LogbookMappings(allSessions: .init(), processing: all, cars: [])
        #expect(mappings.processing(for: Self.entry("a")) == DataProcessing(calculatedFields: [Self.field("kph")]))
    }

    @Test func aFieldOfTheNearerLevelIsInForceWholeAndWhereTheOtherWas() {
        let all = [Self.field("kph", "speed * 3.6", "km/h"), Self.field("double", "[aux:kph] * 2", "km/h")]
        let ofCar = [Self.field("boost", "[obd:map] - 100", "kPa")]
        let mappings = LogbookMappings(
            allSessions: .init(), processing: DataProcessing(calculatedFields: all),
            cars: [Car(name: "Red", processing: DataProcessing(calculatedFields: ofCar))])
        // Every level's, those of the level above first, which the ones below them can read.
        #expect(mappings.processing(forCar: "Red").calculatedFields == all + ofCar)
        // The session's `kph` has no unit, and does not borrow the other's.
        let own = Self.field("kph", "[obd:wheel]")
        let entry = Self.entry("a", car: "Red", DataProcessing(calculatedFields: [Self.field("mine"), own]))
        #expect(
            mappings.processing(for: entry).calculatedFields == [own, all[1], ofCar[0], Self.field("mine")],
            "`double` still reads a `kph` that comes before it")
        // Names are told apart as the channels are: `aux:KPH` is another.
        let other = Self.entry("b", DataProcessing(calculatedFields: [Self.field("KPH")]))
        #expect(mappings.processing(for: other).calculatedFields == all + [Self.field("KPH")])
    }

    // MARK: - On disk

    @Test func aSessionAndACarWithNothingSetAreWrittenAsBefore() throws {
        for data in [try JSONEncoder().encode(Self.entry("a")), try JSONEncoder().encode(Car(name: "Red"))] {
            #expect(try #require(String(bytes: data, encoding: .utf8)).contains("processing") == false)
        }
        var cleared = Self.entry("a", DataProcessing(smoothingSeconds: 1))
        cleared.ownProcessing.smoothingSeconds = nil
        #expect(cleared.processing == nil)
    }

    @Test func whatIsSetIsReadBackAndZeroIsNotNothing() throws {
        let set = DataProcessing(
            deriveSpeedFromPosition: false, resampleHertz: 0, smoothingSeconds: 0,
            calculatedFields: [Self.field("kph", "speed * 3.6", "km/h")])
        let entry = try JSONDecoder().decode(LogbookEntry.self, from: JSONEncoder().encode(Self.entry("a", set)))
        #expect(entry.ownProcessing == set)
        let car = try JSONDecoder().decode(Car.self, from: JSONEncoder().encode(Car(name: "Red", processing: set)))
        #expect(car.processing == set)
        let text = try #require(String(bytes: JSONEncoder().encode(set), encoding: .utf8))
        #expect(!text.contains("deriveHeadingFromPosition"), "what is not set is not written")
    }

    /// As a build before #935 wrote them, and with the key there and nothing in it.
    @Test func aSessionAndAGarageFromBeforeHaveNothingSet() throws {
        for extra in ["", #", "processing": {}"#] {
            let entry = try JSONDecoder().decode(
                LogbookEntry.self,
                from: Data(
                    #"""
                    {"id": "6F9619FF-8B86-D011-B42D-00CF4FC964FF", "car": "Red", "driver": "", "laps": [],
                     "file": {"path": "/d/a.csv", "contentHash": "a", "byteCount": 1, "importerID": "x"}\#(extra)}
                    """#.utf8))
            #expect(entry.car == "Red" && entry.processing == nil && entry.ownProcessing.isEmpty)
            let cars = try JSONDecoder().decode(
                [Car].self,
                from: Data(
                    #"""
                    [{"id": "6F9619FF-8B86-D011-B42D-00CF4FC964FF", "name": "Red", "notes": "Mine."\#(extra)}]
                    """#.utf8))
            #expect(cars.map(\.notes) == ["Mine."] && cars[0].processing.isEmpty)
        }
    }

    @Test func settingsKeepsTheFieldsAndUnreadableTextIsNone() throws {
        let (defaults, name) = try LogbookMappingsTests.settings()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(DataProcessing.inSettings(defaults).isEmpty)
        let fields = [Self.field("kph", "speed * 3.6", "km/h"), Self.field("a", "1")]
        DataProcessing(smoothingSeconds: 1, calculatedFields: fields).keepInSettings(defaults)
        #expect(DataProcessing.inSettings(defaults) == DataProcessing(calculatedFields: fields))
        DataProcessing().keepInSettings(defaults)
        #expect(defaults.value(for: Preferences.calculatedFields).isEmpty)
        defaults.set("[{", for: Preferences.calculatedFields)
        #expect(DataProcessing.inSettings(defaults).isEmpty)
    }

    // MARK: - The garage

    @Test func aCarKeepsItsOwnRenamedMergedAndWithNothingElseToSay() throws {
        let logbook = LogbookMappingsTests.scratch("processing")
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let red = DataProcessing(smoothingSeconds: 1, calculatedFields: [Self.field("a", "1")])
        let blue = DataProcessing(resampleHertz: 25, smoothingSeconds: 2, calculatedFields: [Self.field("a", "2")])
        try logbook.saveCars([Car(name: "Red", processing: red), Car(name: "Blue", processing: blue)])
        #expect(try logbook.tidyGarage() == false, "what is set for a car says something of it")
        try logbook.renameCar("Red", to: "Rosso")
        #expect(logbook.cars().first { $0.name == "Rosso" }?.processing == red)
        try logbook.renameCar("Blue", to: "Rosso")
        #expect(logbook.cars().map(\.processing) == [red.filled(from: blue)])
        #expect(
            red.filled(from: blue).resampleHertz == 25 && red.filled(from: blue).calculatedFields[0].expression == "1")
    }

    @Test func exportAndImportCarryBothLevels() throws {
        let (source, target) = (LogbookMappingsTests.scratch("out"), LogbookMappingsTests.scratch("in"))
        let folder = LogbookMappingsTests.scratch("folder").directory
        defer {
            for url in [source.directory, target.directory, folder] { try? FileManager.default.removeItem(at: url) }
        }
        let own = DataProcessing(smoothingSeconds: 0)
        let car = DataProcessing(resampleHertz: 25, smoothingSeconds: 1)
        try source.save(Self.entry("a", car: "Red", own))
        try source.saveCars([Car(name: "Red", processing: car)])
        try LogbookTransfer.export(source.entries(), cars: source.cars(), to: folder)
        try target.saveCars([Car(name: "red", processing: DataProcessing(smoothingSeconds: 2))])
        try LogbookTransfer.import(from: folder, into: target)
        #expect(target.entries().first?.ownProcessing == own)
        #expect(target.cars().map(\.processing) == [DataProcessing(resampleHertz: 25, smoothingSeconds: 2)])
    }
}

// MARK: - Changing it, and Undo

/// The same Undo as the attribute mapping's, which the Attributes window has at the Logbook's levels.
@Suite("Undo of how a session's data is read (#935)")
@MainActor struct DataProcessingUndoTests {
    typealias Bench = LogbookMappingUndoTests.Bench

    static func field(_ name: String, _ expression: String = "speed") -> CalculatedFieldSpec {
        DataProcessingTests.field(name, expression)
    }

    @Test func aChangeAtEachLevelIsOneNamedStepBackAndForward() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        try bench.logbook.save(entry)
        func own() -> DataProcessing? { bench.logbook.entry(id: entry.id)?.ownProcessing }
        func ofCar() -> DataProcessing? { bench.logbook.cars().first?.processing }
        func ofAll() -> DataProcessing { .inSettings(bench.defaults) }

        let smooth = DataProcessing(smoothingSeconds: 1)
        bench.change([.init(at: .session(entry.id), from: DataProcessing(), to: smooth)])
        #expect(own() == smooth && bench.undo.manager.undoActionName == "Change Smoothing")
        // A car with no record gets one.
        let rate = DataProcessing(resampleHertz: 25)
        bench.change([.init(at: .car("Red"), from: DataProcessing(), to: rate)])
        #expect(ofCar() == rate && bench.undo.manager.undoActionName == "Change Resampling")
        let fields = DataProcessing(calculatedFields: [Self.field("kph")])
        bench.change([.init(at: .allSessions, from: DataProcessing(), to: fields)])
        #expect(ofAll() == fields && bench.undo.manager.undoActionName == "Add Calculated Field")

        bench.undo.manager.undo()
        #expect(ofAll().isEmpty && own() == smooth && ofCar() == rate)
        #expect(bench.undo.manager.redoActionName == "Add Calculated Field", "taken back, it is still the adding")
        bench.undo.manager.undo()
        #expect(ofCar()?.isEmpty == true, "a session names it, so its record stays")
        bench.undo.manager.undo()
        #expect(own()?.isEmpty == true && !bench.undo.manager.canUndo)
        for _ in 0..<3 { bench.undo.manager.redo() }
        #expect(own() == smooth && ofCar() == rate && ofAll() == fields && !bench.undo.manager.canRedo)
    }

    @Test func aCarTidiedAwayWithItsLastSettingComesBackWithIt() throws {
        let bench = try Bench()
        defer { bench.close() }
        let (none, set) = (DataProcessing(), DataProcessing(smoothingSeconds: 1))
        bench.change([.init(at: .car("Spare"), from: none, to: set)])
        let id = bench.logbook.cars().first?.id
        bench.change([.init(at: .car("Spare"), from: set, to: none)])
        #expect(bench.logbook.cars().isEmpty, "nothing names it and nothing is set for it")
        bench.undo.manager.undo()
        #expect(bench.logbook.cars().map(\.processing) == [set] && bench.logbook.cars().first?.id == id)
        bench.undo.manager.undo()
        #expect(bench.logbook.cars().isEmpty && !bench.undo.manager.canUndo)
    }

    @Test func aStepLeavesTheSettingsAndFieldsMadeSince() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a")
        try bench.logbook.save(entry)
        func own() -> DataProcessing? { bench.logbook.entry(id: entry.id)?.ownProcessing }
        let first = DataProcessing(smoothingSeconds: 1, calculatedFields: [Self.field("a"), Self.field("b")])
        bench.change([.init(at: .session(entry.id), from: DataProcessing(), to: first)])
        #expect(bench.undo.manager.undoActionName == "Change Processing", "more than one thing")
        // Somebody else's, in no step of this Undo: another window, or an import.
        var now = try #require(bench.logbook.entry(id: entry.id))
        now.ownProcessing = DataProcessing(
            resampleHertz: 25, smoothingSeconds: 1,
            calculatedFields: [Self.field("a"), Self.field("b", "rpm"), Self.field("c")])
        try bench.logbook.save(now)
        bench.undo.manager.undo()
        #expect(
            own()
                == DataProcessing(resampleHertz: 25, calculatedFields: [Self.field("b", "rpm"), Self.field("c")]))
    }

    @Test func aFieldTakenAwayComesBackWhereItWas() {
        let all = DataProcessing(calculatedFields: [Self.field("a"), Self.field("b"), Self.field("c")])
        let less = DataProcessing(calculatedFields: [Self.field("a"), Self.field("c")])
        #expect(less.changing(less, to: all) == all)
        // And with another added since, it still comes before the one that may read it.
        let since = DataProcessing(calculatedFields: less.calculatedFields + [Self.field("d")])
        #expect(since.changing(less, to: all).calculatedFields.map(\.name) == ["a", "b", "c", "d"])
        // Renamed, it is one gone and one come, in its place.
        let renamed = DataProcessing(calculatedFields: [Self.field("a"), Self.field("x"), Self.field("c")])
        #expect(
            DataProcessing(calculatedFields: all.calculatedFields + [Self.field("d")]).changing(all, to: renamed)
                .calculatedFields.map(\.name) == ["a", "x", "c", "d"])
    }

    @Test func aStepFollowsACarRenamedSince() throws {
        let bench = try Bench()
        defer { bench.close() }
        try bench.logbook.save(LogbookMappingsTests.entry("a", car: "Red"))
        let set = DataProcessing(smoothingSeconds: 1, calculatedFields: [Self.field("kph")])
        bench.change([.init(at: .car("Red"), from: DataProcessing(), to: set)])
        try bench.logbook.renameCar("Red", to: "Rosso")
        bench.undo.manager.undo()
        #expect(bench.logbook.cars().map(\.name) == ["Rosso"] && bench.logbook.cars()[0].processing.isEmpty)
        bench.undo.manager.redo()
        #expect(bench.logbook.cars().map(\.name) == ["Rosso"] && bench.logbook.cars()[0].processing == set)
    }

    @Test func aChangeOfTheFieldsOfAllSessionsIsAppliedBackAndForward() throws {
        let bench = try Bench()
        defer { bench.close() }
        func names() -> [String] { DataProcessing.inSettings(bench.defaults).calculatedFields.map(\.name) }
        let (one, two) = (
            DataProcessing(calculatedFields: [Self.field("a")]),
            DataProcessing(calculatedFields: [Self.field("a"), Self.field("b")])
        )
        one.keepInSettings(bench.defaults)
        let change = try bench.logbook.changeMappings(
            [.init(at: .allSessions, from: one, to: two)], defaults: bench.defaults)
        #expect(!change.isEmpty && change.reversed.reversed == change && names() == ["a", "b"])
        // One added since stays.
        DataProcessing(calculatedFields: two.calculatedFields + [Self.field("c")]).keepInSettings(bench.defaults)
        try bench.logbook.apply(change.reversed, defaults: bench.defaults)
        #expect(names() == ["a", "c"])
        try bench.logbook.apply(change, defaults: bench.defaults)
        #expect(names() == ["a", "b", "c"])
    }

    @Test func theEditMenuSaysWhatChanged() throws {
        let bench = try Bench()
        defer { bench.close() }
        let entry = LogbookMappingsTests.entry("a")
        try bench.logbook.save(entry)
        let place = LogbookMappingPlace.session(entry.id)
        let none = DataProcessing()
        let speed = DataProcessing(deriveSpeedFromPosition: false)
        let both = DataProcessing(deriveSpeedFromPosition: false, deriveHeadingFromPosition: false)
        bench.change([.init(at: place, from: none, to: speed)])
        #expect(bench.undo.manager.undoActionName == "Change Speed from GPS")
        bench.change([.init(at: place, from: speed, to: both)])
        #expect(bench.undo.manager.undoActionName == "Change Heading from GPS")
        // Rows of the mapping with it: the mapping's name, and all of it is one step.
        let brake = LogbookMappingsTests.brake
        bench.change([
            .init(at: place, rows: [brake: LogbookMappingsTests.from("wired")]), .init(at: place, from: both, to: none),
        ])
        #expect(bench.undo.manager.undoActionName == "Change Attribute Mapping")
        bench.undo.manager.undo()
        let now = try #require(bench.logbook.entry(id: entry.id))
        #expect(now.ownMapping.isEmpty && now.ownProcessing == both)
    }

    @Test func whatWasTypedForAValueThatHasChangedSinceIsNotWritten() throws {
        let logbook = LogbookMappingsTests.scratch("late")
        let (defaults, name) = try LogbookMappingsTests.settings()
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: name)
        }
        try logbook.saveCars([Car(name: "Red", processing: DataProcessing(resampleHertz: 10, smoothingSeconds: 2))])
        let drawn = DataProcessing(smoothingSeconds: 1)
        let change = try logbook.changeMappings(
            [.init(at: .car("Red"), from: drawn, to: DataProcessing(smoothingSeconds: 3))], defaults: defaults)
        #expect(change.isEmpty && logbook.cars().first?.processing.smoothingSeconds == 2)
    }

    @Test func onlyTheFieldsOfAllSessionsAreWritten() throws {
        let logbook = LogbookMappingsTests.scratch("all")
        let (defaults, name) = try LogbookMappingsTests.settings()
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: name)
        }
        let change = try logbook.changeMappings(
            [.init(at: .allSessions, from: DataProcessing(), to: DataProcessing(smoothingSeconds: 1))],
            defaults: defaults)
        #expect(change.isEmpty && DataProcessing.inSettings(defaults).isEmpty)
    }

    @Test func aFieldMovedToTheCarIsOneStep() throws {
        let bench = try Bench()
        defer { bench.close() }
        let fields = DataProcessing(calculatedFields: [Self.field("kph")])
        let entry = DataProcessingTests.entry("a", car: "Red", fields)
        try bench.logbook.save(entry)
        bench.change([
            .init(at: .session(entry.id), from: fields, to: DataProcessing()),
            .init(at: .car("Red"), from: DataProcessing(), to: fields),
        ])
        #expect(bench.logbook.entry(id: entry.id)?.processing == nil)
        #expect(bench.logbook.cars().first?.processing == fields)
        #expect(bench.undo.manager.undoActionName == "Change Calculated Field")
        bench.undo.manager.undo()
        #expect(
            bench.logbook.entry(id: entry.id)?.ownProcessing == fields && bench.logbook.cars()[0].processing.isEmpty)
    }

    /// The Logbook window's Undo writes whole sessions and the whole garage.
    @Test func anEditOfTheLogbookTakenBackLeavesWhatWasSetSince() throws {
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
        let since = DataProcessing(smoothingSeconds: 1, calculatedFields: [Self.field("kph")])
        for place in [LogbookMappingPlace.car("Rosso"), .session(entry.id), .car("Spare")] {
            bench.change([.init(at: place, from: DataProcessing(), to: since)])
        }
        try bench.logbook.apply(edit.reversed, defaults: bench.defaults)
        let now = try #require(bench.logbook.entry(id: entry.id))
        #expect(now.notes.isEmpty && now.car == "Red" && now.ownProcessing == since)
        #expect(Set(bench.logbook.cars().map(\.name)) == ["Red", "Spare"])
        #expect(bench.logbook.cars().allSatisfy { $0.processing == since })
    }

    @Test func twoCarsMadeOnePartedAndMadeOneAgainKeepWhatWasSetWhileTheyWereTwo() throws {
        let bench = try Bench()
        defer { bench.close() }
        for (hash, car) in [("a", "Red"), ("b", "Rosso")] {
            try bench.logbook.save(LogbookMappingsTests.entry(hash, car: car))
            try bench.logbook.addToGarage(car)
        }
        let before = bench.logbook.snapshot()
        let name = try bench.logbook.renameCar("Rosso", to: "Red")
        let merge = LogbookChange(
            from: before, to: bench.logbook.snapshot(), renaming: Garage.renaming("Rosso", to: name, in: before))
        let parted = try bench.logbook.apply(merge.reversed, defaults: bench.defaults)
        bench.change([.init(at: .car("Rosso"), from: DataProcessing(), to: DataProcessing(smoothingSeconds: 1))])
        try bench.logbook.apply(parted.reversed, defaults: bench.defaults)
        #expect(bench.logbook.cars().map(\.processing) == [DataProcessing(smoothingSeconds: 1)])
    }
}
