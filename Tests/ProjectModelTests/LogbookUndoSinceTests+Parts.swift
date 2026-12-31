import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

// What is put back inside a session's grouped fields, its laps and its day, and what goes whole.
extension LogbookUndoSinceTests {
    static func entry(
        coaching: CoachingSettings? = nil, day: UUID? = nil, laps: [Double] = [60, 61, 62]
    ) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/d/a.csv", contentHash: "a", byteCount: 1, importerID: "x"), car: "Red",
            laps: laps.enumerated().map { .init(number: $0.offset + 1, seconds: $0.element, isComplete: true) },
            bestLap: laps.min(), bestLapNumber: 1, trackDayID: day, coaching: coaching)
        entry.optimalLap = 59
        return entry
    }

    /// `entry` edited by `edit`, then written by `since`; then as the edit's Undo and its Redo leave it.
    static func undone(
        _ entry: LogbookEntry, edit: (inout LogbookEntry) -> Void, since: (inout LogbookEntry) -> Void
    ) throws -> (undone: LogbookEntry, redone: LogbookEntry) {
        let logbook = logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        try logbook.save(entry)
        let before = logbook.snapshot()
        var changed = try #require(logbook.entry(id: entry.id))
        edit(&changed)
        try logbook.save(changed)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        var written = try #require(logbook.entry(id: entry.id))
        since(&written)
        try logbook.save(written)
        let made = try logbook.apply(change.reversed)
        let undone = try #require(logbook.entry(id: entry.id))
        try logbook.apply(made.reversed)
        return (undone, try #require(logbook.entry(id: entry.id)))
    }

    @Test func aFieldAddedToASessionADayOrAClipIsPutBackToo() {
        func fields(_ value: Any) -> Set<String> { Set(Swift.Mirror(reflecting: value).children.compactMap(\.label)) }
        let entry = Self.entry()
        // A new field is lost by Undo, or outlives it, until `LogbookChange+Since.swift` puts it: say it there, then here.
        #expect(
            fields(entry) == [
                "id", "file", "circuitID", "trackName", "configuration", "date", "car", "driver", "laps", "bestLap",
                "bestLapNumber", "optimalLap", "fastestRollingLap", "topSpeed", "distanceMeters", "notes", "tags",
                "conditions", "projects", "furtherFiles", "exports", "corners", "cornerMeasurement", "lapMeasurement",
                "splitsMeasurement", "gps", "gpsMeasurement", "grip", "gripMeasurement", "figuresMeasurement",
                "trackDayID", "durationSeconds", "coaching", "runLines", "course", "coursePath", "measuresPerformance",
                "performance", "penaltyPerCone", "lapMarks", "optimalSources", "weatherLookedUp", "attributeMappings",
                "processing", "figuresMappingKey", "unreadMappingKey", "lapFiguresBehind", "lapTiming",
                "circuitLineTried", "added", "dayDate", "modified",
            ])
        #expect(
            fields(CoachingSettings(dataInputID: InputID(entry.id))) == [
                "dataInputID", "lap", "reference", "alignByPosition", "traffic", "dismissedTraffic", "lapMarks",
            ])
        #expect(
            fields(entry.conditions) == ["weather", "track", "ambientCelsius", "tyres", "setup", "sheet", "lookedUp"])
        #expect(
            fields(entry.conditions.sheet) == [
                "name", "coldPressure", "hotPressure", "bled", "camber", "toe", "toeUnit", "rideHeight", "bump",
                "rebound", "antiRollBar", "wing",
            ])
        #expect(fields(entry.conditions.sheet.camber) == ["frontLeft", "frontRight", "rearLeft", "rearRight"])
        #expect(fields(entry.conditions.sheet.toe) == ["front", "rear"])
        #expect(fields(entry.conditions.sheet.antiRollBar) == ["front", "rear"])
        #expect(
            fields(entry.file) == ["path", "bookmark", "contentHash", "byteCount", "importerID", "lineUp"])
        #expect(
            fields(entry.laps[0]) == [
                "number", "seconds", "isComplete", "cones", "offCourse", "sectors", "topSpeed", "minSpeed",
                "notCounted",
            ])
        // Put whole, each known by its first field.
        #expect(fields(TrafficSpan(start: 0, end: 1)) == ["id", "start", "end", "kind"])
        #expect(fields(LapMark(time: 1, reason: .flag)) == ["id", "time", "reason"])
        #expect(
            fields(TrackDay(date: Date())) == [
                "id", "date", "circuitID", "trackName", "car", "driver", "notes", "tags", "conditions", "clips",
                "penaltyPerCone", "added", "modified",
            ])
        #expect(
            fields(ClipRecord(path: "", byteCount: 0, fingerprint: "")) == [
                "id", "path", "bookmark", "byteCount", "fingerprint", "chapterPaths", "durationSeconds", "recordedAt",
                "recordedAtSeconds", "clock", "hasGPS", "sessionID", "matchedBy", "lineUp",
            ])
    }

    // MARK: Inside a grouped field

    @Test func theTyresTakenBackLeaveThePressuresNotedSince() throws {
        let (undone, redone) = try Self.undone(Self.entry()) {
            $0.conditions.tyres = "Slicks"
            $0.conditions.sheet.coldPressure.frontLeft = 150
        } since: {
            $0.conditions.sheet.coldPressure.frontRight = 160
            $0.conditions.sheet.wing = "3"
        }
        #expect(undone.conditions.tyres.isEmpty)
        #expect(undone.conditions.sheet.coldPressure == .init(frontRight: 160))
        #expect(undone.conditions.sheet.wing == "3")
        #expect(redone.conditions.tyres == "Slicks")
        #expect(redone.conditions.sheet.coldPressure == .init(frontLeft: 150, frontRight: 160))
    }

    @Test func theSurfaceTakenBackLeavesTheAirThatWasLookedUpAndSaysSo() throws {
        let (undone, redone) = try Self.undone(Self.entry()) {
            $0.conditions.track = .damp
        } since: {
            ($0.conditions.ambientCelsius, $0.conditions.lookedUp) = (12, [.air])
        }
        #expect(undone.conditions.track == nil && undone.conditions.ambientCelsius == 12)
        #expect(undone.conditions.lookedUp == [.air])
        #expect(redone.conditions.track == .damp && redone.conditions.lookedUp == [.air])
    }

    @Test func aToeTakenBackIsInItsUnit() throws {
        let (undone, _) = try Self.undone(Self.entry()) {
            ($0.conditions.sheet.toe, $0.conditions.sheet.toeUnit) = (.init(front: 0.2), .degrees)
        } since: {
            $0.conditions.sheet.toe.rear = 0.1
        }
        #expect(undone.conditions.sheet.toe.isEmpty && undone.conditions.sheet.toeUnit == .millimeters)
    }

    @Test func marksSavedOnASessionTakenBackLeaveTheOneMadeSince() throws {
        let (first, second) = (TrafficSpan(start: 1, end: 2), TrafficSpan(start: 5, end: 6, kind: .flag))
        let (undone, redone) = try Self.undone(Self.entry()) {
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id), traffic: [first])
        } since: {
            $0.coaching?.traffic.append(second)
            $0.coaching?.lap = 2
        }
        #expect(undone.coaching?.traffic == [second] && undone.coaching?.lap == 2)
        #expect(redone.coaching?.traffic == [first, second] && redone.coaching?.lap == 2)
    }

    /// Marks a video saved in place of the session's own (#1081): its own come back beside the one made since. A corner
    /// marked again since is as it was marked then, not twice.
    @Test func marksSavedInPlaceOfOthersGiveThoseBack() throws {
        let (own, saved) = (TrafficSpan(start: 1, end: 3), TrafficSpan(start: 5, end: 6))
        let (elsewhere, again) = (TrafficSpan(start: 8, end: 9), TrafficSpan(start: 1.2, end: 3.1, kind: .flag))
        for (since, back) in [(elsewhere, [own, elsewhere]), (again, [again])] {
            var entry = Self.entry()
            entry.coaching = CoachingSettings(dataInputID: InputID(entry.id), traffic: [own])
            let (undone, redone) = try Self.undone(entry) {
                $0.coaching?.traffic = [saved]
            } since: {
                $0.coaching?.traffic.append(since)
            }
            #expect(undone.traffic == back)
            #expect(redone.traffic == [saved, since])
        }
    }

    /// Marking the next corner as Coaching does may cut into the saved mark, as **Mark as Traffic** marks the stretch the
    /// suggestion is about with the corner's own (#1081). What is left of the saved mark is the save's, whichever end it
    /// has, and goes with it; the session's own comes back.
    @Test(arguments: [(2.0, 4.5, TrafficSpan.Kind?.some(.traffic)), (7.5, 9, .flag), (5.5, 6.5, nil)])
    func aSavedMarkCutIntoSinceGoesWhole(start: Double, end: Double, kind: TrafficSpan.Kind?) throws {
        let (own, saved) = (TrafficSpan(start: 5, end: 7), TrafficSpan(start: 4, end: 8))
        var entry = Self.entry()
        entry.coaching = CoachingSettings(dataInputID: InputID(entry.id), traffic: [own])
        let (undone, redone) = try Self.undone(entry) {
            $0.coaching?.traffic = [saved]
        } since: {
            let marks = $0.traffic.marking(start, end, as: kind)
            $0.coaching?.traffic = marks
        }
        func seconds(_ entry: LogbookEntry) -> [[Double]] {
            entry.traffic.map { [$0.start, $0.end] }.sorted { $0[0] < $1[0] }
        }
        let since = kind == nil ? [] : [[start, end]]
        #expect(seconds(undone) == ([[5, 7]] + since).sorted { $0[0] < $1[0] })
        #expect(undone.traffic.contains(own))
        #expect(seconds(redone) == ([[4, 8]] + since).sorted { $0[0] < $1[0] })
    }

    /// Nothing of the session's own was there: cut into, the saved mark still has something to take back, until all of it
    /// is cleared.
    @Test func whatIsLeftOfASavedMarkIsStillToTakeBack() {
        let before = Self.entry()
        var now = before
        now.coaching = CoachingSettings(dataInputID: InputID(before.id), traffic: [TrafficSpan(start: 4, end: 8)])
        let undo = LogbookChange(of: before, to: now).reversed
        func mark(_ start: Double, _ end: Double, as kind: TrafficSpan.Kind?) {
            let marks = now.traffic.marking(start, end, as: kind)
            now.coaching?.traffic = marks
        }
        mark(5, 7, as: nil)
        #expect(now.traffic.count == 2 && undo.alters(now))
        mark(3, 9, as: .flag)
        #expect(now.traffic.count == 1 && !undo.alters(now))
    }

    /// The marks are moments of the session and go whatever times its laps. Its lap 2 is another lap by then: the lap
    /// it is coached with stays as it is.
    @Test func marksTakenBackAfterTheLapsAreTimedAgainLeaveTheLapAlone() throws {
        let (saved, since) = (TrafficSpan(start: 5, end: 6), TrafficSpan(start: 8, end: 9))
        let (undone, redone) = try Self.undone(Self.entry()) {
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id), lap: 2, traffic: [saved])
        } since: {
            $0.laps = [90, 91].enumerated().map { .init(number: $0.offset + 1, seconds: $0.element, isComplete: true) }
            ($0.bestLap, $0.bestLapNumber) = (90, 1)
            $0.coaching?.lap = nil
            $0.coaching?.traffic.append(since)
        }
        #expect(undone.traffic == [since] && undone.coaching?.lap == nil && undone.laps.map(\.seconds) == [90, 91])
        #expect(redone.traffic == [saved, since] && redone.coaching?.lap == nil)
    }

    @Test func aChangeSaysWhetherAnythingOfItIsLeftToTakeBack() {
        let before = Self.entry()
        let (saved, since) = (TrafficSpan(start: 5, end: 6), TrafficSpan(start: 8, end: 9))
        var after = before
        after.coaching = CoachingSettings(dataInputID: InputID(before.id), traffic: [saved])
        let undo = LogbookChange(of: before, to: after).reversed
        #expect(undo.alters(after) && !undo.alters(before))
        var now = after
        now.coaching?.traffic = [saved, since]
        #expect(undo.alters(now))
        now.coaching?.traffic = [since]
        #expect(!undo.alters(now))
        now.coaching?.traffic = []
        #expect(!undo.alters(now), "no marks, and nothing else chosen, is as before")
        #expect(!undo.alters(Self.entry()), "another session")
    }

    @Test func choicesASessionHadNoneOfAreTakenBackToNone() throws {
        let (undone, _) = try Self.undone(Self.entry()) {
            $0.coaching = CoachingSettings(dataInputID: InputID($0.id), traffic: [.init(start: 1, end: 2)])
        } since: {
            $0.notes = "Windy"
        }
        #expect(undone.coaching == nil && undone.notes == "Windy")
    }

    @Test func aLoggerTakenOffComesBackAndTheVideoMadeSinceStays() throws {
        var entry = Self.entry()
        entry.furtherFiles = [.init(path: "/d/ecu.csv", contentHash: "e", byteCount: 1, importerID: "x")]
        entry.projects = [.init(path: "/v/old.onboardproj", name: "old")]
        let (undone, redone) = try Self.undone(entry) {
            $0.furtherFiles = []
        } since: {
            $0.projects.append(.init(path: "/v/new.onboardproj", name: "new"))
        }
        #expect(undone.furtherFiles == entry.furtherFiles && undone.projects.map(\.name) == ["old", "new"])
        #expect(redone.furtherFiles.isEmpty && redone.projects.map(\.name) == ["old", "new"])
    }

    // MARK: Laps

    @Test func aLapLeftOutTakenBackLeavesAnotherLeftOutSince() throws {
        func leaveOut(_ number: Int, best: Int, _ entry: inout LogbookEntry) {
            entry.lapMarks.append(LapMark(time: Double(number) * 60, reason: .traffic))
            entry.laps[number - 1].notCounted = .traffic
            (entry.bestLap, entry.bestLapNumber) = (entry.laps[best - 1].seconds, best)
        }
        let (undone, redone) = try Self.undone(Self.entry()) {
            leaveOut(1, best: 2, &$0)
        } since: {
            leaveOut(2, best: 3, &$0)
        }
        #expect(undone.lapMarks.map(\.time) == [120] && undone.laps.map(\.counts) == [true, false, true])
        #expect(undone.bestLap == 60 && undone.bestLapNumber == 1)
        #expect(undone.needsReading(withMapping: ""), "the optimal lap was read without lap 1 too, or with both")
        #expect(undone.optimalLap == nil, "none until it is read, should the file not be there")
        #expect(redone.lapMarks.map(\.time).sorted() == [60, 120])
        #expect(redone.laps.map(\.counts) == [false, false, true] && redone.bestLapNumber == 3)
        #expect(redone.needsReading(withMapping: ""))
    }

    @Test func aLapLeftOutTakenBackAloneNeedsNoReading() throws {
        let (undone, _) = try Self.undone(Self.entry()) {
            $0.lapMarks = [LapMark(time: 30, reason: .traffic)]
            $0.laps[0].notCounted = .traffic
            ($0.bestLap, $0.bestLapNumber, $0.optimalLap) = (61, 2, 60)
        } since: {
            $0.notes = "Windy"
        }
        #expect(undone.lapMarks.isEmpty && undone.bestLap == 60 && undone.optimalLap == 59 && undone.notes == "Windy")
        #expect(!undone.needsReading(withMapping: ""))
    }

    @Test func figuresReadSinceStayUnlessTheEditTakenBackIsWhatTheyWereReadFor() throws {
        // Read again of themselves: newer, and of the same mapping.
        let kept = try Self.undone(Self.entry()) {
            $0.notes = "Windy"
        } since: {
            ($0.topSpeed, $0.optimalLap) = (50, 58)
        }
        #expect(kept.undone.topSpeed == 50 && kept.undone.optimalLap == 58 && kept.undone.notes.isEmpty)

        // Read for the car it was given: the ones from before are its first car's.
        let back = try Self.undone(Self.entry()) {
            $0.car = "Blue"
        } since: {
            ($0.optimalLap, $0.figuresMappingKey) = (58, "blue")
            $0.projects = [.init(path: "/v/a.onboardproj", name: "a")]
        }
        #expect(back.undone.optimalLap == 59 && back.undone.figuresMappingKey == nil)
        #expect(back.undone.projects.count == 1)
    }

    @Test func aRunsConesTakenBackLeaveAnothersAndItsBestIsWorkedOut() throws {
        var entry = Self.entry()
        entry.runLines = RunLines(
            start: LapLineSpec(latitude: 1, longitude: 1), finish: LapLineSpec(latitude: 1.1, longitude: 1))
        let (undone, redone) = try Self.undone(entry) {
            $0.laps[0].cones = 1
            $0.applyPenalties()
        } since: {
            $0.laps[1].cones = 2
            $0.applyPenalties()
        }
        #expect(undone.laps.map(\.cones) == [0, 2, 0] && undone.bestLap == 60 && undone.bestLapNumber == 1)
        #expect(redone.laps.map(\.cones) == [1, 2, 0] && redone.bestLapNumber == redone.laps[0].number)
    }

    /// The lines a video gave the file since, with the runs read between them and the course they are on.
    @Test func runsTimedSinceInAVideoStayWithTheirCourse() throws {
        let lines = RunLines(
            start: LapLineSpec(latitude: 1, longitude: 1), finish: LapLineSpec(latitude: 1.1, longitude: 1))
        let course = CourseTag(name: "Lot 6")
        let (undone, redone) = try Self.undone(Self.entry()) {
            $0.car = "Blue"
        } since: {
            $0.laps = [.init(number: 1, seconds: 40, isComplete: true)]
            ($0.runLines, $0.course, $0.coursePath) = (lines, course, [.init(latitude: 1, longitude: 1)])
            $0.applyPenalties()
        }
        for found in [undone, redone] {
            #expect(found.runLines == lines && found.course == course && found.coursePath.count == 1)
            #expect(found.laps.map(\.seconds) == [40] && found.bestLap == 40)
        }
        #expect(undone.car == "Red" && redone.car == "Blue")
    }

    // MARK: Its date

    @Test func aSessionWrittenSinceKeepsTheDateOfThat() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var entry = Self.entry()
        entry.modified = Date(timeIntervalSince1970: 1000)
        try logbook.save(entry, keepingModified: true)
        let before = logbook.snapshot()
        entry.car = "Blue"
        entry.modified = Date(timeIntervalSince1970: 2000)
        try logbook.save(entry, keepingModified: true)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        try logbook.apply(change.reversed)
        #expect(logbook.entry(id: entry.id) == before.entries.first, "as it was, its date too")

        try logbook.apply(change)
        entry.notes = "Windy"
        entry.modified = Date(timeIntervalSince1970: 3000)
        try logbook.save(entry, keepingModified: true)
        try logbook.apply(change.reversed)
        #expect(logbook.entry(id: entry.id)?.modified == Date(timeIntervalSince1970: 3000))
    }
}
