import Foundation
import TelemetryKit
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

    /// #981: what was given up for want of a line is taken up with another, once, and not before.
    @Test func whatNoLineTimedIsTriedAgainWithAnother() {
        let (a, b) = (LapLineSpec(latitude: 1, longitude: 2), LapLineSpec(latitude: 3, longitude: 4))
        let (session, other) = (UUID(), UUID())
        var tried = LapLinesTried()
        tried.note(LapLines(own: nil, circuit: a), for: session)
        tried.note(LapLines(own: a), for: other)
        #expect(tried.sessions == [session, other] && tried[session] == LapLines(circuit: a))
        #expect(tried.takeChanged(now: [session: LapLines(circuit: a), other: LapLines(own: a)]).isEmpty)
        // The configuration has been given a line.
        let now = [session: LapLines(own: b, circuit: a), other: LapLines(own: a)]
        #expect(tried.takeChanged(now: now) == [session] && tried[session] == nil)
        #expect(tried.takeChanged(now: now).isEmpty, "once")
        // Its laps found, it is not looked for again.
        tried.note(nil, for: other)
        #expect(tried.takeChanged(now: [other: LapLines(own: b)]).isEmpty)
        // One that has gone is not kept for ever.
        tried.note(LapLines(), for: session)
        #expect(tried.takeChanged(now: [:]) == [session] && tried.sessions.isEmpty)
    }

    /// Which lap is too short to be complete goes by the distance, which a mapping may read from another
    /// channel: it chooses between two lines, and turns down neither.
    @Test func ofTheLinesThatTimeTheLapsTheOneThatLeavesTheSameCompleteIsChosen() {
        func read(_ seconds: [Double], complete: [Bool]) -> TelemetrySession {
            var (session, start) = (TelemetrySession(info: SessionInfo(sourceFormat: "x"), channels: []), 0.0)
            for (index, lap) in zip(seconds, complete).enumerated() {
                session.laps.append(Lap(number: index, start: start, end: start + lap.0, isComplete: lap.1))
                start += lap.0
            }
            return session
        }
        var entry = LogbookMappingsTests.entry("a", car: "Red")
        entry.laps = [(0, 30.0, false), (1, 90, true), (2, 60, false)].map {
            LogbookEntry.LapRecord(number: $0.0, seconds: $0.1, isComplete: $0.2)
        }
        let lines = (1...3).map { LapLineSpec(latitude: Double($0), longitude: 0) }
        let others = read([40, 80, 60], complete: [false, true, false])
        let alike = read([30, 90, 60], complete: [false, true, true])
        let same = read([30, 90, 60], complete: [false, true, false])
        func chosen(_ readings: [TelemetrySession?]) -> (session: TelemetrySession, line: LapLineSpec)? {
            entry.timed(by: Array(lines.prefix(readings.count))) { readings[Int($0.latitude) - 1] }
        }
        let best = chosen([others, alike, same])
        #expect(best?.session.laps == same.laps && best?.line == lines[2])
        let next = chosen([others, alike])
        #expect(next?.session.laps == alike.laps && next?.line == lines[1], "still the entry's laps")
        #expect(chosen([alike, others])?.line == lines[0])
        #expect(chosen([others, nil]) == nil && chosen([]) == nil)
    }

    @Test func theCircuitsLineIsTriedBeforeItsConfigurations() {
        let (a, b) = (LapLineSpec(latitude: 1, longitude: 2), LapLineSpec(latitude: 3, longitude: 4))
        #expect(LapLines(own: a, circuit: b).inOrder == [b, a])
        #expect(LapLines(own: a).inOrder == [a] && LapLines(own: a, circuit: a).inOrder == [a])
        #expect(LapLines().inOrder.isEmpty)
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
    }

    /// With no lap they share, the clock says it: a car is on one drive at a time.
    @Test func aDriveWithoutLapsIsKnownByWhenItWasDriven() {
        func drive(
            at minutes: Double? = 0, meters: Double = 10_000, key: String? = nil, car: String = "",
            seconds: Double = 600
        ) -> LogbookEntry {
            var entry = LogbookMappingsTests.entry(UUID().uuidString, car: car)
            entry.date = minutes.map { Date(timeIntervalSince1970: 1_700_000_000 + $0 * 60) }
            entry.durationSeconds = seconds
            entry.distanceMeters = meters
            entry.figuresMappingKey = key
            return entry
        }
        let kept = drive(car: "Red")
        // Another export, dated by its header some minutes before, read through another mapping; either way round.
        let export = drive(at: -4, meters: 22_369, key: "k")
        #expect(kept.isSameSession(as: export) && export.isSameSession(as: kept))
        // The next drive of the day, as long to the second, is another: before and after, short runs too.
        for minutes in [-10.0, 10, 45] {
            #expect(!kept.isSameSession(as: drive(at: minutes, meters: 22_369, key: "k", car: "Red")))
        }
        #expect(
            !drive(seconds: 48).isSameSession(as: drive(at: 1, meters: 22_369, key: "k", seconds: 48.1)))
        // Two cars on the track at once, two lengths of drive, and one mapping with two distances are two drives.
        #expect(!kept.isSameSession(as: drive(meters: 22_369, key: "k", car: "Blue")))
        #expect(!kept.isSameSession(as: drive(meters: 22_369, key: "k", seconds: 603)))
        #expect(!kept.isSameSession(as: drive(meters: 22_369)))
        // With no date the distance decides.
        #expect(!kept.isSameSession(as: drive(at: nil, meters: 22_369, key: "k")))
        #expect(kept.isSameSession(as: drive(at: nil, key: "k")))
    }

    /// Laps read again are put on the session as it is now: the driver's cones and notes with them.
    @Test func lapsReadAgainKeepWhatTheDriverSaidMeanwhile() {
        var latest = LogbookMappingsTests.entry("a")
        latest.laps = [
            .init(number: 1, seconds: 60, isComplete: false), .init(number: 2, seconds: 50, isComplete: true),
        ]
        latest.lapMeasurement = 1
        var read = latest
        read.laps = [.init(number: 1, seconds: 48, isComplete: true), .init(number: 2, seconds: 50, isComplete: true)]
        (read.bestLap, read.bestLapNumber, read.lapMeasurement) = (48, 1, 2)
        latest.laps[1].cones = 2
        latest.notes = "Cold tyres."
        let taken = latest.takingLaps(from: read)
        #expect(taken.laps.map(\.seconds) == [48, 50] && taken.laps.map(\.cones) == [0, 2])
        #expect(taken.bestLapNumber == 1 && taken.lapMeasurement == 2 && taken.notes == "Cold tyres.")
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
