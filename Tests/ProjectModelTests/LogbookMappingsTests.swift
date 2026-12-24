import Foundation
import Testing

@testable import ProjectModel

/// #931: what each attribute is read from can be set for a session, for a car or for all sessions, and a
/// session is read through all three. The columns and units here are invented.
@Suite("Attribute mapping by session, by car and for all (#931)")
struct LogbookMappingsTests {
    static let brake = "brake"
    static let speed = "speed"

    static func scratch(_ name: String = "mappings") -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)"))
    }

    /// Settings of the test's own.
    static func settings() throws -> (defaults: UserDefaults, name: String) {
        let name = "mappings-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: name)), name)
    }

    static func entry(_ hash: String, car: String = "", mapping: AttributeMappingTable = .init()) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/d/\(hash).csv", contentHash: hash, byteCount: 1, importerID: "x"),
            date: Date(timeIntervalSince1970: 1_700_000_000), car: car, topSpeed: 40)
        entry.ownMapping = mapping
        return entry
    }

    static func from(_ column: String, in unit: String? = nil) -> AttributeMapping {
        AttributeMapping(source: column, sourceUnit: unit)
    }

    // MARK: - The chain

    @Test func aSessionsOwnComesBeforeItsCarsAndItsCarsBeforeTheOneForAll() {
        let mappings = LogbookMappings(
            allSessions: .init([Self.brake: Self.from("all"), Self.speed: Self.from("all speed")]),
            cars: [Car(name: "Red", attributeMappings: .init([Self.brake: Self.from("car")]))])
        let own = Self.entry("a", car: "Red", mapping: .init([Self.brake: Self.from("own")]))
        #expect(mappings.inForce(for: own)[Self.brake].source == "own")
        #expect(mappings.inForce(for: Self.entry("b", car: "Red"))[Self.brake].source == "car")
        #expect(mappings.inForce(for: Self.entry("c", car: " red "))[Self.brake].source == "car", "one car, one name")
        #expect(mappings.inForce(for: Self.entry("d", car: "Blue"))[Self.brake].source == "all")
        #expect(mappings.inForce(for: Self.entry("e"))[Self.brake].source == "all", "no car named")
        // What neither the session nor its car says is the one for all's, and then the data's.
        #expect(mappings.inForce(for: own)[Self.speed].source == "all speed")
        #expect(mappings.inForce(for: own)["rpm"].isAutomatic)
        #expect(mappings.ownTable(ofCar: "Red") == .init([Self.brake: Self.from("car")]))
        #expect(mappings.ownTable(ofCar: "Blue").isEmpty)
    }

    @Test func eachFieldIsFilledOnItsOwnAndASignGoesWithItsColumn() {
        let mappings = LogbookMappings(
            allSessions: .init([Self.brake: AttributeMapping(displayUnit: "bar", reversed: true)]),
            cars: [Car(name: "Red", attributeMappings: .init([Self.brake: AttributeMapping(sourceUnit: "kPa")]))])
        let unit = Self.entry("a", car: "Red", mapping: .init([Self.brake: AttributeMapping(threshold: 2)]))
        #expect(
            mappings.inForce(for: unit)[Self.brake]
                == AttributeMapping(sourceUnit: "kPa", displayUnit: "bar", threshold: 2, reversed: true))
        let column = Self.entry("b", car: "Red", mapping: .init([Self.brake: Self.from("own")]))
        #expect(mappings.inForce(for: column)[Self.brake].reversed == nil, "the sign was another column's")
        #expect(mappings.inForce(for: column)[Self.brake].sourceUnit == "kPa")
    }

    @Test func theChainFoldedIntoOneTableSaysWhatThreeLevelsDo() {
        let tables = [
            AttributeMappingTable([Self.brake: AttributeMapping(threshold: 3)]),
            .init([Self.brake: AttributeMapping(source: "b", reversed: true), Self.speed: Self.from("s")]),
            .init([Self.brake: AttributeMapping(source: "c", sourceUnit: "psi", reversed: false)]),
        ]
        let resolver = AttributeMappingResolver(global: tables[2], project: tables[1], input: tables[0])
        let folded = tables[0].filled(from: tables[1]).filled(from: tables[2])
        for role in resolver.mappedRoles { #expect(folded[role] == resolver.resolved(role)) }
    }

    // MARK: - The key a reading is known by

    @Test func theKeySaysHowAFileIsReadAndNotHowItIsShown() {
        let read = AttributeMappingTable([Self.brake: Self.from("b", in: "kPa")])
        #expect(AttributeMappingTable().readingKey.isEmpty)
        #expect(!read.readingKey.isEmpty && read.readingKey == AttributeMappingTable(read.rows).readingKey)
        #expect(read.readingKey != AttributeMappingTable([Self.brake: Self.from("b", in: "psi")]).readingKey)
        let shown = AttributeMappingTable([Self.brake: AttributeMapping(displayUnit: "bar", threshold: 4)])
        #expect(shown.readingKey.isEmpty, "a display unit and a threshold read nothing differently")
        #expect(AttributeMappingTable([Self.brake: AttributeMapping(reversed: false)]).readingKey.isEmpty)
        #expect(!AttributeMappingTable([Self.brake: AttributeMapping(reversed: true)]).readingKey.isEmpty)
        #expect(!AttributeMappingTable().readingKey(roles: ["b": Self.brake]).isEmpty, "a video's older overrides")
    }

    @Test func onlyTheSessionsWhoseMappingInForceChangedAreDue() {
        let own = Self.entry("own", car: "Red", mapping: .init([Self.brake: Self.from("own", in: "kPa")]))
        let gap = Self.entry("gap", car: "Red", mapping: .init([Self.brake: AttributeMapping(sourceUnit: "psi")]))
        let plain = Self.entry("plain", car: "Red")
        let other = Self.entry("other", car: "Blue")
        var entries = [own, gap, plain, other]
        let before = LogbookMappings()
        for index in entries.indices {
            let key = before.inForce(for: entries[index]).readingKey
            entries[index].figuresMappingKey = key.isEmpty ? nil : key
        }
        #expect(before.due(in: entries).isEmpty)
        let car = Car(name: "Red", attributeMappings: .init([Self.brake: Self.from("wired", in: "bar")]))
        let due = LogbookMappings(cars: [car]).due(in: entries)
        #expect(Set(due.keys) == [gap.id, plain.id], "the one that says it all itself and the other car are not")
        #expect(due[plain.id] == car.attributeMappings.readingKey)
        // Shown in another unit: nothing to read.
        let shown = Car(name: "Red", attributeMappings: .init([Self.brake: AttributeMapping(displayUnit: "bar")]))
        #expect(LogbookMappings(cars: [shown]).due(in: entries).isEmpty)
    }

    @Test func aFileThatCouldNotBeReadIsLeftUntilAnotherMappingIsInForce() {
        let first = LogbookMappings(allSessions: .init([Self.brake: Self.from("b")]))
        var entry = Self.entry("a")
        entry.unreadMappingKey = first.allSessions.readingKey
        #expect(first.due(in: [entry]).isEmpty)
        #expect(entry.couldNotBeRead(withMapping: first.allSessions.readingKey))
        let second = LogbookMappings(allSessions: .init([Self.brake: Self.from("c")]))
        #expect(Set(second.due(in: [entry]).keys) == [entry.id])
        #expect(!entry.couldNotBeRead(withMapping: second.allSessions.readingKey))
        // Cleared again, its figures are right as they are.
        #expect(LogbookMappings().due(in: [entry]).isEmpty && !entry.couldNotBeRead(withMapping: ""))
    }

    // MARK: - On disk

    @Test func aSessionAndACarWithNoneAreWrittenAsBeforeAndReadAsBefore() throws {
        let entry = try JSONEncoder().encode(Self.entry("a", car: "Red"))
        let car = try JSONEncoder().encode(Car(name: "Red"))
        for data in [entry, car] {
            let text = try #require(String(bytes: data, encoding: .utf8))
            #expect(!text.contains("attributeMappings") && !text.contains("MappingKey"))
        }
        #expect(try JSONDecoder().decode(LogbookEntry.self, from: entry).ownMapping.isEmpty)
        #expect(try JSONDecoder().decode(Car.self, from: car).attributeMappings.isEmpty)
        // One cleared is one never set, on disk as in memory.
        var cleared = Self.entry("a", mapping: .init([Self.brake: Self.from("b")]))
        cleared.ownMapping[Self.brake] = AttributeMapping()
        #expect(cleared.attributeMappings == nil)
        // A row that turns a sign back is an opinion, not an absence.
        let turned = Self.entry("a", mapping: .init([Self.brake: AttributeMapping(reversed: false)]))
        let again = try JSONDecoder().decode(LogbookEntry.self, from: JSONEncoder().encode(turned))
        #expect(again.ownMapping[Self.brake].reversed == false)
    }

}

extension LogbookMappingsTests {
    // MARK: - The car's record

    @Test func renamingACarKeepsItsMapping() throws {
        let logbook = Self.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let table = AttributeMappingTable([Self.brake: Self.from("b")])
        try logbook.saveCars([Car(name: "Rde", attributeMappings: table)])
        try logbook.save(Self.entry("a", car: "Rde"))
        try logbook.renameCar("Rde", to: "Red")
        #expect(logbook.cars().map(\.name) == ["Red"] && logbook.cars().first?.attributeMappings == table)
        #expect(logbook.entries().allSatisfy { logbook.mappings(allSessions: .init()).inForce(for: $0) == table })
    }

    @Test func twoSpellingsMadeOneKeepTheSurvivingNamesWithGapsFilled() throws {
        let logbook = Self.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let red = AttributeMappingTable([Self.brake: Self.from("red brake")])
        let other = AttributeMappingTable([
            Self.brake: Self.from("other brake", in: "kPa"), Self.speed: Self.from("other speed"),
        ])
        try logbook.saveCars([Car(name: "Red", attributeMappings: red), Car(name: "Red car", attributeMappings: other)])
        try logbook.save(Self.entry("a", car: "Red car"))
        try logbook.renameCar("Red car", to: "Red")
        let kept = try #require(logbook.cars().first)
        #expect(logbook.cars().count == 1)
        #expect(kept.attributeMappings[Self.brake] == Self.from("red brake", in: "kPa"))
        #expect(kept.attributeMappings[Self.speed].source == "other speed")
    }

    @Test func aCarWithAMappingStaysInTheGarage() throws {
        let logbook = Self.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.saveCars([
            Car(name: "Typo"), Car(name: "Red", attributeMappings: .init([Self.brake: Self.from("b")])),
        ])
        try logbook.tidyGarage()
        #expect(logbook.cars().map(\.name) == ["Red"])
    }

    // MARK: - Out and in again

    @Test func exportAndImportCarryBothLevels() throws {
        let (source, target) = (Self.scratch("out"), Self.scratch("in"))
        let folder = Self.scratch("folder").directory
        defer {
            for url in [source.directory, target.directory, folder] { try? FileManager.default.removeItem(at: url) }
        }
        let own = AttributeMappingTable([Self.brake: Self.from("own")])
        let car = AttributeMappingTable([Self.brake: Self.from("car", in: "kPa"), Self.speed: Self.from("s")])
        var sent = Self.entry("a", car: "Red", mapping: own)
        sent.unreadMappingKey = "said of this Mac's copy"
        try source.save(sent)
        try source.saveCars([Car(name: "Red", attributeMappings: car)])
        try LogbookTransfer.export(source.entries(), cars: source.cars(), to: folder)
        // One that knows the car, with a mapping of its own for it and notes.
        let mine = AttributeMappingTable([Self.brake: Self.from("mine")])
        try target.saveCars([Car(name: "red", notes: "Mine.", attributeMappings: mine)])
        try LogbookTransfer.import(from: folder, into: target)
        let arrived = try #require(target.entries().first)
        #expect(arrived.ownMapping == own && arrived.unreadMappingKey == nil)
        let known = try #require(target.cars().first)
        #expect(target.cars().count == 1 && known.notes == "Mine.")
        #expect(known.attributeMappings[Self.brake] == Self.from("mine", in: "kPa"), "its own, the gap filled")
        #expect(known.attributeMappings[Self.speed].source == "s")
        // And one that does not.
        let empty = Self.scratch("empty")
        defer { try? FileManager.default.removeItem(at: empty.directory) }
        try LogbookTransfer.import(from: folder, into: empty)
        #expect(empty.cars().first?.attributeMappings == car)
    }

    // MARK: - Changing one, and Undo

    @Test func aChangeAtEachLevelIsTakenBackAndMadeAgain() throws {
        let logbook = Self.scratch()
        let (defaults, suite) = try Self.settings()
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let entry = Self.entry("a", car: "Red")
        try logbook.save(entry)
        func read(_ place: LogbookMappingPlace) -> AttributeMappingTable {
            switch place {
            case .session(let id): logbook.entry(id: id)?.ownMapping ?? .init()
            case .car(let name): logbook.mappings(allSessions: .init()).ownTable(ofCar: name)
            case .allSessions: .inSettings(defaults)
            }
        }
        let rows = [Self.brake: Self.from("b", in: "kPa")]
        for place in [LogbookMappingPlace.session(entry.id), .car("Red"), .allSessions] {
            let change = try logbook.changeMappings([.init(at: place, rows: rows)], defaults: defaults)
            #expect(read(place).rows == rows)
            try logbook.apply(change.reversed, defaults: defaults)
            #expect(read(place).isEmpty)
            try logbook.apply(change, defaults: defaults)
            #expect(read(place).rows == rows)
            // Cleared, and nothing left to change.
            let clear = LogbookMappingEdit(at: place, from: read(place), to: .init())
            #expect(try !logbook.changeMappings([clear], defaults: defaults).isEmpty)
            #expect(read(place).isEmpty)
            #expect(try logbook.changeMappings([clear], defaults: defaults).isEmpty)
        }
        #expect(LogbookEditName.changingMapping == "Change Attribute Mapping")
        var changed = entry
        changed.ownMapping = .init(rows)
        #expect(LogbookEditName.of(entry, changed) == LogbookEditName.changingMapping)
    }

    @Test func aRowMovedUpIsOneStepAndLeavesWhatSettingsWasGivenSince() throws {
        let logbook = Self.scratch()
        let (defaults, suite) = try Self.settings()
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let row = Self.from("b")
        let entry = Self.entry("a", car: "Red", mapping: .init([Self.brake: row]))
        try logbook.save(entry)
        let change = try logbook.changeMappings(
            [
                .init(at: .session(entry.id), rows: [Self.brake: AttributeMapping()]),
                .init(at: .car("Red"), rows: [Self.speed: Self.from("s")]),
                .init(at: .allSessions, rows: [Self.brake: row]),
            ], defaults: defaults)
        #expect(logbook.entry(id: entry.id)?.ownMapping.isEmpty == true)
        #expect(logbook.cars().first?.name == "Red", "a car with no record gets one")
        #expect(AttributeMappingTable.inSettings(defaults)[Self.brake] == row)
        // Another attribute set in a video's Attributes window meanwhile.
        AttributeMappingTable.inSettings(defaults).setting(["rpm": Self.from("r")]).keepInSettings(defaults)
        try logbook.apply(change.reversed, defaults: defaults)
        #expect(logbook.entry(id: entry.id)?.ownMapping[Self.brake] == row)
        #expect(logbook.cars().isEmpty)
        #expect(AttributeMappingTable.inSettings(defaults).rows == ["rpm": Self.from("r")])
    }

    @Test func undoOfAnEditPutsBackTheFiguresAndWhatTheyWereReadWith() throws {
        let logbook = Self.scratch()
        let (defaults, suite) = try Self.settings()
        defer {
            try? FileManager.default.removeItem(at: logbook.directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let entry = Self.entry("a")
        try logbook.save(entry)
        let edit = LogbookMappingEdit(at: .session(entry.id), rows: [Self.brake: Self.from("b")])
        let change = try logbook.changeMappings([edit], defaults: defaults)
        func due() -> Bool { !LogbookMappings().due(in: logbook.entries()).isEmpty }
        #expect(due())
        // Read again, as bookkeeping.
        var read = try #require(logbook.entry(id: entry.id))
        read.topSpeed = 50
        read.figuresMappingKey = read.ownMapping.readingKey
        try logbook.save(read)
        #expect(!due())
        try logbook.apply(change.reversed, defaults: defaults)
        #expect(logbook.entry(id: entry.id)?.topSpeed == 40 && !due(), "nothing to read: they are those figures")
        try logbook.apply(change, defaults: defaults)
        #expect(due(), "Redo wrote the mapping and not its figures")
    }
}

@Suite("The count of sessions read for a mapping (#931)")
struct MappingReadingQueueTests {
    let ids = (0..<3).map { _ in UUID() }

    func due(_ indices: [Int], key: String) -> [(id: UUID, key: String)] { indices.map { (ids[$0], key) } }

    @Test func aChangeMadeMeanwhileJoinsTheCount() {
        var queue = MappingReadingQueue()
        #expect(!queue.isReading)
        queue.set(due: due([0, 1], key: "a"))
        #expect(queue.total == 2 && queue.done == 0 && queue.isReading)
        #expect(queue.next() == ids[0])
        // A reload while the first is read finds it still due, and is no news.
        queue.set(due: due([0, 1], key: "a"))
        #expect(queue.total == 2)
        queue.finish(.read)
        #expect(queue.done == 1)
        // The mapping changes: the second is waiting already, the first is read once more, the third is new.
        queue.set(due: due([0, 1, 2], key: "b"))
        #expect(queue.total == 4 && queue.done == 1)
        for _ in 0..<3 {
            #expect(queue.next() != nil)
            queue.finish(.read)
        }
        #expect(queue.done == 4 && queue.total == 4)
        #expect(queue.next() == nil && queue.total == 0 && queue.done == 0 && !queue.isReading)
    }

    @Test func theOneBeingReadIsReadAgainForAnotherMapping() {
        var queue = MappingReadingQueue()
        queue.set(due: due([0], key: "a"))
        _ = queue.next()
        queue.set(due: due([0], key: "b"))
        #expect(queue.total == 2)
        queue.finish(.nothingToDo)
        #expect(queue.next() == ids[0])
    }

    @Test func oneNoLongerDueLeavesTheCount() {
        var queue = MappingReadingQueue()
        queue.set(due: due([0, 1], key: "a"))
        queue.set(due: due([1], key: "a"))
        #expect(queue.total == 1 && queue.next() == ids[1])
    }

    @Test func aFileThatIsNotThereIsLookedForOnceARunAndNamed() {
        var queue = MappingReadingQueue()
        queue.set(due: due([0], key: "a"))
        _ = queue.next()
        queue.finish(.missing)
        #expect(queue.unread == [ids[0]] && queue.next() == nil)
        queue.set(due: due([0], key: "a"))
        #expect(!queue.isReading && queue.unread == [ids[0]])
        // For another mapping it is looked for again.
        queue.set(due: due([0], key: "b"))
        #expect(queue.isReading && queue.unread.isEmpty)
        // And one an earlier launch could not read is named without being read.
        queue.set(due: [], unreadable: [ids[2]])
        #expect(!queue.isReading && queue.unread == [ids[2]])
    }
}
