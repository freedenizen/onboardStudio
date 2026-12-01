import Foundation
import Importers
import TelemetryKit
import Testing

@testable import ProjectModel

/// #753: a session's top speed, distance and lap speeds in the Logbook are read only where its GPS
/// was sound — not where the file says its receiver had no full fix, and not around a jump.
@Suite("Logbook figures read around unsound GPS (#753)")
struct SoundGPSFiguresTests {
    /// A car lapping a 100 m circle, ten rows a second, with a speed of its own: 25 m/s give or
    /// take 5. Inside `bad` its speed reads 60 m/s and its positions leap 400 m either way.
    struct Drive {
        var seconds = 60.0
        var bad: ClosedRange<Double>?
        /// A second stretch like `bad`.
        var alsoBad: ClosedRange<Double>?
        /// Positions 5 km east of the circle, as from a receiver that came back from a stretch
        /// without a fix somewhere else and called it a full fix; the speed reads true.
        var away: ClosedRange<Double>?
        /// Whether the importer reports `bad` and `alsoBad` as without a full fix.
        var reported = true
        /// One position 20 m east of where the car is…
        var jumpAt: Double?
        /// …and the speed reading 60 m/s here, except near the jump itself.
        var fastAroundJump: ClosedRange<Double>?
        /// A distance column the file gives itself, as a logger's own odometer.
        var ownDistance = false
        var jumpMargin = GPSQuality.Options().jumpMarginSeconds

        static func cleanSpeed(_ time: Double) -> Double { 25 + 5 * sin(time / 5) }

        func isBad(_ time: Double) -> Bool { [bad, alsoBad].contains { $0?.contains(time) ?? false } }

        func table() -> RawTable {
            let times = (0..<Int(seconds * 10)).map { Double($0) / 10 }
            var lat: [Double?] = []
            var lon: [Double?] = []
            var speed: [Double?] = []
            var distance: [Double?] = []
            for (index, time) in times.enumerated() {
                let angle = 25 * time / 100
                let north = 100 * sin(angle)
                var east = 100 * (1 - cos(angle))
                if isBad(time) { east += index.isMultiple(of: 2) ? 400 : -400 }
                if let jumpAt, abs(time - jumpAt) < 0.05 { east += 20 }
                if away?.contains(time) ?? false { east += 5000 }
                lat.append(38 + north / 110_540)
                lon.append(-122 + east / (111_320 * cos(38 * Double.pi / 180)))
                let fast = isBad(time) || (fastAroundJump?.contains(time) ?? false)
                speed.append(fast ? 60 : Self.cleanSpeed(time))
                distance.append(25 * time)
            }
            var columns = [
                RawColumn(name: "lat", unit: .degrees, suggestedRole: .latitude, values: lat),
                RawColumn(name: "lon", unit: .degrees, suggestedRole: .longitude, values: lon),
                RawColumn(name: "speed", unit: .metersPerSecond, suggestedRole: .speed, values: speed),
            ]
            if ownDistance {
                columns.append(RawColumn(name: "odometer", unit: .meters, suggestedRole: .distance, values: distance))
            }
            var table = RawTable(
                info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: 1_780_000_000)),
                times: times, columns: columns)
            if reported {
                table.withoutFix = [bad, alsoBad].compactMap { $0 }.map {
                    GPSQuality.Gap(start: $0.lowerBound, end: $0.upperBound)
                }
            }
            return table
        }

        func session() -> TelemetrySession {
            var options = SessionBuilder.Options()
            options.gpsQuality.jumpMarginSeconds = jumpMargin
            return SessionBuilder.build(table(), options: options)
        }

        func entry() throws -> LogbookEntry {
            try LogbookEntry.make(session: session(), file: LapSplitsTests.fixture, importerID: "test", circuitID: nil)
        }

        /// The largest clean speed among the rows `keep` keeps.
        func cleanTop(where keep: (Double) -> Bool) -> Double {
            (0..<Int(seconds * 10)).map { Double($0) / 10 }.filter(keep).map(Self.cleanSpeed).max() ?? 0
        }
    }

    /// The analytic path: the arcs either side of a stretch from `start` to `end`, and the chord
    /// across it.
    static func bridged(from start: Double, to end: Double, seconds: Double = 59.9) -> Double {
        let arcs = 25 * start + 25 * (seconds - end)
        return arcs + 2 * 100 * sin(25 * (end - start) / 100 / 2)
    }

    static func raw(_ session: TelemetrySession) -> (top: Double?, distance: Double?) {
        let channel = session[.distance]
        let distance = zip2(channel?.minValue, channel?.maxValue).flatMap { $1 > $0 ? $1 - $0 : nil }
        return (session[.speed]?.maxValue, distance)
    }

    @Test func aStretchTheFileSaysHadNoFixIsLeftOut() throws {
        // A margin of nothing, so it is the file's stretch alone that is left out here.
        let drive = Drive(bad: 20...30, jumpMargin: 0)
        let session = drive.session()
        let entry = try drive.entry()
        let clean = drive.cleanTop { !(20...30).contains($0) }
        #expect(entry.topSpeed == clean)
        #expect(Self.raw(session).top == 60, "the channel still carries the readings")
        let distance = try #require(entry.distanceMeters)
        let expected = Self.bridged(from: 19.9, to: 30.1)
        #expect(abs(distance - expected) / expected < 0.015, "\(distance) against \(expected)")
        #expect((Self.raw(session).distance ?? 0) > 3 * distance, "not the leaps")
        #expect(entry.gps?.leftOutMessage?.hasPrefix("Top speed and distance are read without") == true)
        #expect(entry.figuresMeasurement == LogbookEntry.figuresMeasurement && !entry.needsFigureReading)
    }

    /// The receiver came back from a stretch without a fix 5 km away and drove on there, sure of
    /// itself, until it leapt back across a second stretch: neither leap is a bridge the car could
    /// have driven, so neither counts, and the drive at the far place is its steps.
    @Test func aBridgeFasterThanTheCarCountsNothing() throws {
        let drive = Drive(bad: 20...22, alsoBad: 28...30, away: 22.1...27.9, jumpMargin: 0)
        let session = drive.session()
        let entry = try drive.entry()
        let distance = try #require(entry.distanceMeters)
        // 0–19.9 s and 30.1–59.9 s on the circle, 22.1–27.9 s at the far place, all at 25 m/s.
        let expected = 25 * (19.9 + (59.9 - 30.1) + (27.9 - 22.1))
        #expect(abs(distance - expected) / expected < 0.015, "\(distance) against \(expected)")
        #expect(distance < 2_000, "not the two 5 km leaps")
        #expect(entry.topSpeed == drive.cleanTop { !(20...22).contains($0) && !(28...30).contains($0) })

        // With no speed to judge a bridge by, every stretch is bridged, as before.
        var unspeeded = session
        unspeeded.remove(.speed)
        let bridged = try #require(LogbookEntry.distance(of: unspeeded))
        #expect(bridged > expected + 9_000, "both leaps")
        #expect(bridged < (Self.raw(session).distance ?? 0), "still not the leaps inside the stretches")
    }

    @Test func aJumpIsLeftOutWithItsMarginAndAMarginOfNothingLeavesThemIn() throws {
        var drive = Drive(jumpAt: 30, fastAroundJump: 27...29.5)
        let session = drive.session()
        let jumps = session.gpsQuality?.jumps ?? []
        #expect(jumps.count == 1 && abs((jumps.first ?? 0) - 30) < 0.2)
        let entry = try drive.entry()
        let jump = try #require(jumps.first)
        #expect(entry.topSpeed == drive.cleanTop { abs($0 - jump) > 5 })
        let distance = try #require(entry.distanceMeters)
        let expected = Self.bridged(from: jump - 5, to: jump + 5)
        #expect(abs(distance - expected) / expected < 0.015, "\(distance) against \(expected)")

        drive.jumpMargin = 0
        let unmargined = try drive.entry()
        #expect(unmargined.topSpeed == 60, "the readings beside the jump are counted again")
        #expect(unmargined.gps?.unsoundStretches == [GPSQuality.Gap(start: jump, end: jump)])
    }

    @Test func aFilesOwnDistanceIsReadAsBeforeEvenWithJumps() throws {
        let drive = Drive(jumpAt: 30, fastAroundJump: 27...29.5, ownDistance: true)
        let session = drive.session()
        #expect(!(session.gpsQuality?.jumps.isEmpty ?? true) && !session.isDerivedFromPositions(.distance))
        let entry = try drive.entry()
        #expect(entry.distanceMeters == Self.raw(session).distance)
        #expect(entry.gps?.leftOutMessage?.hasPrefix("Top speed is read without") == true)
        #expect((entry.topSpeed ?? 60) < 60, "the top speed is still read around the jump")
    }

    @Test func eachLapReadsItsSoundPartAndALapWhollyInsideHasNone() throws {
        var session = Drive(bad: 20...30, jumpMargin: 0).session()
        session.laps = [
            Lap(number: 1, start: 0, end: 22, isComplete: true),
            Lap(number: 2, start: 22, end: 28, isComplete: true),
            Lap(number: 3, start: 28, end: 60, isComplete: true),
        ]
        var entry = LogbookEntry(file: .init(path: "/x.csv", contentHash: "x", byteCount: 1, importerID: "test"))
        entry.readLaps(of: session)
        let laps = Dictionary(uniqueKeysWithValues: entry.laps.map { ($0.number, $0) })
        let drive = Drive()
        #expect(laps[1]?.topSpeed == drive.cleanTop { $0 < 20 })
        #expect(laps[2]?.topSpeed == nil && laps[2]?.minSpeed == nil)
        #expect(laps[3]?.topSpeed == drive.cleanTop { $0 > 30 })
    }

    @Test func theSeasonSumsTheCorrectedDistance() throws {
        let drive = Drive(bad: 20...30, jumpMargin: 0)
        let entry = try drive.entry()
        var clean = try Drive().entry()
        clean.id = UUID()
        let raw = Self.raw(drive.session()).distance ?? 0
        let year = SeasonSummary.year(of: entry)
        let season = SeasonSummary.make(entries: [entry, clean], year: year)
        let summed = try #require(season.distanceMeters)
        #expect(summed == (entry.distanceMeters ?? 0) + (clean.distanceMeters ?? 0))
        #expect(summed < raw, "not the leaps")
    }

    /// The figures of a session with no stretch to leave out are what they were before #753, to
    /// the bit: every telemetry fixture that imports.
    @Test func aSessionWithNothingUnsoundReadsAsItAlwaysDid() throws {
        let fixtures = LapSplitsTests.fixture.deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil)
            .filter { !$0.hasDirectoryPath }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var checked: [String] = []
        for url in files {
            guard let session = try? FormatDetector.importSession(at: url) else { continue }
            let raw = Self.raw(session)
            let listed = session.laps.listed
            // Nothing left out: the Logbook's path gives what the old one gave.
            #expect(SessionStats.topSpeed(of: session, leavingOut: []) == raw.top, "\(url.lastPathComponent)")
            #expect(
                SessionStats.speedRanges(of: listed, in: session, leavingOut: [])
                    == SessionStats.speedRanges(of: listed, in: session), "\(url.lastPathComponent)")
            guard session.unsoundStretches.isEmpty else { continue }
            let entry = try LogbookEntry.make(session: session, file: url, importerID: "test", circuitID: nil)
            #expect(entry.topSpeed == raw.top, "\(url.lastPathComponent)")
            #expect(entry.distanceMeters == raw.distance, "\(url.lastPathComponent)")
            let speeds = SessionStats.speedRanges(of: listed, in: session)
            for lap in entry.laps {
                #expect(lap.topSpeed == speeds[lap.number]?.upperBound, "\(url.lastPathComponent) lap \(lap.number)")
                #expect(lap.minSpeed == speeds[lap.number]?.lowerBound, "\(url.lastPathComponent) lap \(lap.number)")
            }
            #expect(entry.gps?.leftOutMessage == nil, "\(url.lastPathComponent)")
            checked.append(url.lastPathComponent)
        }
        #expect(checked.count >= 14, "every telemetry fixture: \(checked)")
    }

    // MARK: - Entries already in the logbook

    /// An entry as a build before #753 left it: the raw figures, its GPS without stretches, no stamp.
    static func asBefore(_ entry: LogbookEntry, from session: TelemetrySession) -> LogbookEntry {
        var old = entry
        old.topSpeed = Self.raw(session).top
        old.distanceMeters = Self.raw(session).distance
        old.gps?.unsoundStretches = []
        old.gps?.distanceFromPositions = false
        old.figuresMeasurement = 0
        return old
    }

    @Test func anEntryFromBeforeWithABadStretchGetsTheCorrectedFigures() throws {
        let drive = Drive(jumpAt: 30, fastAroundJump: 27...29.5)
        let session = drive.session()
        let fresh = try drive.entry()
        var old = Self.asBefore(fresh, from: session)
        #expect(old.topSpeed == 60 && old.gps?.leftOutMessage == nil, "what it said, without saying why")
        #expect(old.needsFigureReading && old.needsAReading, "its positions jumped")
        old.notes = "Cold tyres."
        old.readFigures(of: session)
        #expect(old.topSpeed == fresh.topSpeed && old.distanceMeters == fresh.distanceMeters)
        #expect(old.gps == fresh.gps && old.laps == fresh.laps)
        #expect(old.notes == "Cold tyres." && !old.needsFigureReading)
        let again = try JSONDecoder().decode(LogbookEntry.self, from: JSONEncoder().encode(old))
        #expect(again.figuresMeasurement == LogbookEntry.figuresMeasurement && !again.needsFigureReading)
    }

    @Test func onlyAnEntryWhoseFiguresCouldDifferIsReadAgain() throws {
        // A logger's session judged before, with no jump: nothing it could change.
        let clean = Self.asBefore(try Drive().entry(), from: Drive().session())
        #expect(!clean.needsFigureReading)
        // A camera's recording is read again whatever its GPS said; so is a session never judged.
        var camera = clean
        camera.file.path = "/day/GX010001.MP4"
        #expect(camera.needsFigureReading)
        let json = #"{"file": {"path": "/c.csv", "contentHash": "c", "byteCount": 1, "importerID": "rc"}}"#
        let unjudged = try JSONDecoder().decode(LogbookEntry.self, from: Data(json.utf8))
        #expect(unjudged.figuresMeasurement == 0 && unjudged.needsFigureReading)
    }
}

private func zip2<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
    guard let a, let b else { return nil }
    return (a, b)
}
