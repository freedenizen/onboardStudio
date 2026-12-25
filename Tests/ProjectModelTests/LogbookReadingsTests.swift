import Foundation
import Testing

@testable import ProjectModel

/// What a change of mapping reaches (#931): which sessions, and what was made from them.
@Suite("What another attribute mapping reaches in the Logbook (#931)")
struct LogbookReadingsTests {
    static let metres = AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "m/s")])
    static let feet = AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "ft/s")])

    /// Whether or not any of them has been read into memory.
    @Test func everySessionWithAnotherMappingInForceIsReachedAndNoOther() {
        let red = LogbookMappingsTests.entry("a", car: "Red")
        let own = LogbookMappingsTests.entry("b", car: "Red", mapping: Self.feet)
        let blue = LogbookMappingsTests.entry("c", car: "Blue")
        let entries = [red, own, blue]
        var readings = LogbookReadings()
        // The first look is what there is: nothing has changed.
        #expect(readings.reached(in: entries, by: LogbookMappings()).isEmpty)
        let ofRed = LogbookMappings(cars: [Car(name: "Red", attributeMappings: Self.metres)])
        #expect(readings.reached(in: entries, by: ofRed) == [red.id])
        #expect(readings.reached(in: entries, by: ofRed).isEmpty, "once")
        #expect(readings.reached(in: entries, by: LogbookMappings(allSessions: Self.metres)) == [blue.id])
        // Another car is another mapping; another way to show it is not.
        var moved = red
        moved.car = "Green"
        let shown = LogbookMappings(
            allSessions: AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "m/s", displayUnit: "mph")]),
            cars: [Car(name: "Green", attributeMappings: Self.feet)])
        #expect(readings.reached(in: [moved, own, blue], by: shown) == [red.id])
    }

    @Test func aSessionPutBackByUndoIsComparedWithWhatItWasLastReadWith() {
        let entry = LogbookMappingsTests.entry("a", car: "Red")
        var readings = LogbookReadings()
        _ = readings.reached(in: [entry], by: LogbookMappings())
        #expect(readings.reached(in: [], by: LogbookMappings(allSessions: Self.metres)).isEmpty)
        #expect(readings.reached(in: [entry], by: LogbookMappings(allSessions: Self.metres)) == [entry.id])
        // One added meanwhile was never read with another.
        let new = LogbookMappingsTests.entry("b")
        #expect(readings.reached(in: [entry, new], by: LogbookMappings(allSessions: Self.metres)).isEmpty)
        // One read before the Logbook was, for a video, is known by what it was read with.
        var early = LogbookReadings()
        early.note(entry, mappings: LogbookMappings())
        early.note(entry, mappings: LogbookMappings(allSessions: Self.metres))
        #expect(early.sessions == [entry.id])
        #expect(early.reached(in: [entry, new], by: LogbookMappings(allSessions: Self.metres)) == [entry.id])
    }

    @Test func whatWasMadeFromASessionGoesWithItsReadingAndNothingElseDoes() {
        let ids = (0..<4).map { _ in UUID() }
        var made = MadeFromSessions<String, Int>()
        made.keep(1, for: "ab", from: [ids[0], ids[1]])
        made.keep(2, for: "cd", from: [ids[2], ids[3]])
        made.keep(3, for: "ab", from: [ids[0], ids[1]])
        #expect(made["ab"] == 3 && made["cd"] == 2 && made["x"] == nil)
        made.forget(from: [ids[1]])
        #expect(made["ab"] == nil && made["cd"] == 2)
        made.keepOnly(4, for: "ab", from: [ids[0]])
        #expect(made["ab"] == 4 && made["cd"] == nil)
    }

    /// The same drive in another file, one of the two read through a mapping that makes it further.
    @Test func aDriveIsKnownByItsLapsWhenItsDistanceWasReadAnotherWay() {
        func drive(_ hash: String, meters: Double, key: String?, laps: [Double]) -> LogbookEntry {
            var entry = LogbookMappingsTests.entry(hash)
            entry.durationSeconds = 600
            entry.distanceMeters = meters
            entry.figuresMappingKey = key
            entry.laps = laps.enumerated().map { .init(number: $0 + 1, seconds: $1, isComplete: true) }
            return entry
        }
        let kept = drive("a", meters: 10_000, key: nil, laps: [100, 99])
        #expect(!kept.isSameSession(as: drive("b", meters: 22_369, key: nil, laps: [100, 99])))
        #expect(kept.isSameSession(as: drive("b", meters: 22_369, key: "k", laps: [100, 99])))
        #expect(!kept.isSameSession(as: drive("b", meters: 22_369, key: "k", laps: [100, 98])))
        // With no lap to say so, how far still does.
        #expect(!kept.isSameSession(as: drive("b", meters: 22_369, key: "k", laps: [])))
        #expect(kept.isSameSession(as: drive("b", meters: 10_000, key: "k", laps: [])))
    }

    // MARK: - One step of Undo over several levels

    /// A row taken off a session and put on its car, and on all sessions, in one edit: Undo and then Redo.
    @Test func anEditOfSeveralLevelsIsTakenBackAndMadeAgainAsOne() throws {
        let logbook = LogbookMappingsTests.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (defaults, name) = try LogbookMappingsTests.settings()
        defer { defaults.removePersistentDomain(forName: name) }
        let entry = LogbookMappingsTests.entry("a", car: "Red", mapping: Self.metres)
        try logbook.save(entry)
        AttributeMappingTable(["brake": AttributeMapping(source: "p1")]).keepInSettings(defaults)
        func levels() -> [AttributeMappingTable?] {
            let mappings = logbook.mappings(allSessions: .inSettings(defaults))
            return [logbook.entry(id: entry.id)?.ownMapping, mappings.ownTable(ofCar: "Red"), mappings.allSessions]
        }
        let before = levels()
        let change = try logbook.changeMappings(
            [
                .init(at: .session(entry.id), from: Self.metres, to: .init()),
                .init(at: .car("Red"), rows: Self.metres.rows),
                .init(at: .allSessions, rows: ["throttle": AttributeMapping(source: "t1")]),
            ], defaults: defaults)
        let after = levels()
        #expect(after[0]?.isEmpty == true && after[1] == Self.metres && after[2]?.rows.count == 2)
        for _ in 0..<2 {
            try logbook.apply(change.reversed, defaults: defaults)
            #expect(levels() == before && logbook.cars().isEmpty, "the car's record was made by the edit")
            try logbook.apply(change.reversed.reversed, defaults: defaults)
            #expect(levels() == after)
        }
    }
}
