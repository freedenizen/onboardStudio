import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #935 through the files: a session of the Logbook is read with the smoothing, the resampling and the calculated
/// fields in force for it, and its kept figures again when another is. Its laps are what they were recorded as.
extension LogbookMappingReadingTests {
    static func smoothing(_ seconds: Double, car: String = "Red") -> LogbookMappings {
        LogbookMappings(
            allSessions: .init(), processing: .init(),
            cars: [Car(name: car, processing: DataProcessing(smoothingSeconds: seconds))])
    }

    static let kph = CalculatedFieldSpec(name: "kph", expression: "speed * 3.6", unit: "km/h")

    /// An invented drive: six laps of two straights and two hairpins, ten positions a second, without laps of the
    /// logger's own.
    func hairpins() throws -> URL {
        let (straight, radius) = (400.0, 10.0)
        let (bend, length) = (Double.pi * radius, 2 * straight + 2 * Double.pi * radius)
        func point(_ travelled: Double) -> (x: Double, y: Double) {
            let into = travelled.truncatingRemainder(dividingBy: length)
            switch into {
            case ..<straight: return (into, 0)
            case ..<(straight + bend):
                let angle = (into - straight) / radius
                return (straight + radius * sin(angle), -radius + radius * cos(angle))
            case ..<(2 * straight + bend): return (straight - (into - straight - bend), -2 * radius)
            default:
                let angle = (into - 2 * straight - bend) / radius
                return (-radius * sin(angle), -radius - radius * cos(angle))
            }
        }
        var lines = ["# RaceRender Data", "Time,Latitude,Longitude,MPH"]
        var (travelled, time) = (straight - 50, 0.0)
        while travelled < length * 7 {
            let into = travelled.truncatingRemainder(dividingBy: straight + bend)
            let metres = into > straight ? 10 : min(10 + min(into, straight - into) * 0.2, 40 - travelled / 1_000)
            let (x, y) = point(travelled)
            lines.append(
                String(
                    format: "%.1f,%.8f,%.8f,%.3f", time, 45 + y / 110_540,
                    -122 + x / (111_320 * cos(45 * Double.pi / 180)), metres / Self.mph))
            travelled += metres / 10
            time += 0.1
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "hairpins.csv")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// It in the Logbook, timed by a line two metres to each side in the middle of a hairpin.
    func timedInAHairpin() throws -> LogbookEntry {
        let url = try hairpins()
        let line = LapLineSpec(
            latitude: 45 - 10 / 110_540, longitude: -122 + 410 / (111_320 * cos(45 * Double.pi / 180)),
            headingDegrees: 180, halfWidthMeters: 2)
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv", circuitID: nil,
            car: "Red")
        entry.lapTiming = .circuit(line, configuration: nil, sectors: SectorSpec())
        entry.readLaps(of: try #require(LogbookReferences.load(entry, as: .asInTheFile, tracks: nil)))
        try #require(entry.completeLapCount == 6 && entry.sectorCount == 3 && !entry.corners.isEmpty)
        try logbook.save(entry)
        return try #require(logbook.entry(id: entry.id))
    }

    // MARK: - Nobody's Logbook is read again on updating

    /// What the build before read is what this one reads, figure for figure, with nothing set at any level.
    @Test(arguments: [true, false]) func withNothingSetASessionIsReadAsItWas(mapped: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        let mappings = LogbookMappings(
            allSessions: mapped ? Self.metres : .init(), processing: .init(), cars: [Car(name: "Red")])
        #expect(await readDue(mappings) == (mapped ? [entry.id] : []), "only a mapping makes one due, as before")
        let kept = try #require(logbook.entry(id: entry.id))
        // As a video's file is read, which is how the Logbook read one before.
        var settings = DataInputSettings(attributeMappings: mappings.inForce(for: entry))
        settings.importerID = "racerender-csv"
        let url = try #require(entry.resolveFile())
        let old = try ProjectCompiler.importData(at: url, settings: settings)
        let new = try #require(LogbookReferences.load(entry, through: mappings, tracks: nil))
        #expect(new.channels == old.channels && new.laps == old.laps && new.sectors == old.sectors)
        #expect(new.mappingKey == mappings.inForce(for: entry).readingKey && new.readingKey == new.mappingKey)
        let fresh = try LogbookEntry.make(session: old, file: url, importerID: "racerender-csv", circuitID: nil)
        #expect(kept.laps == fresh.laps && kept.topSpeed == fresh.topSpeed && kept.corners == fresh.corners)
        #expect(kept.distanceMeters == fresh.distanceMeters && kept.gps == fresh.gps && kept.grip == fresh.grip)
        #expect(kept.optimalLap == fresh.optimalLap && kept.fastestRollingLap == fresh.fastestRollingLap)
        #expect(kept.figuresMappingKey == fresh.figuresMappingKey)
    }

    // MARK: - Reading again

    @Test func aCarsSmoothingIsReadIntoTheFiguresAndMovesNoTime() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let before = try timedInAHairpin()
        let mappings = Self.smoothing(3)
        #expect(await readDue(mappings) == [before.id])
        let after = try #require(logbook.entry(id: before.id))
        #expect(after.figuresMappingKey == mappings.reading(for: after).figuresKey && mappings.due(in: [after]).isEmpty)
        #expect(after.laps.map(\.seconds) == before.laps.map(\.seconds) && after.bestLap == before.bestLap)
        #expect(after.laps.map(\.sectors) == before.laps.map(\.sectors))
        #expect(after.optimalLap == before.optimalLap && after.fastestRollingLap == before.fastestRollingLap)
        #expect(after.distanceMeters == before.distanceMeters && after.lapFiguresBehind == nil)
        // The speeds do follow.
        #expect(try #require(after.topSpeed) < #require(before.topSpeed))
        #expect(
            try #require(after.corners.first?.minimumSpeed) > #require(before.corners.first?.minimumSpeed))
        // And back, to what they were.
        _ = await readDue(LogbookMappings())
        let back = try #require(logbook.entry(id: before.id))
        #expect(back.topSpeed == before.topSpeed && back.corners == before.corners && back.laps == before.laps)
        #expect(back.figuresMappingKey == nil)
    }

    @Test func aCalculatedFieldIsReadWithAndMakesNothingDue() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        let mappings = LogbookMappings(
            allSessions: .init(), processing: DataProcessing(calculatedFields: [Self.kph]), cars: [])
        let session = try #require(LogbookReferences.load(entry, through: mappings, tracks: nil))
        let speed = try #require(session[.speed]?.maxValue)
        #expect(try abs(#require(session[.aux("kph")]?.maxValue) - speed * 3.6) < 1e-9)
        #expect(mappings.due(in: [entry]).isEmpty && session.mappingKey.isEmpty)
        #expect(session.readingKey == mappings.reading(for: entry).key && !session.readingKey.isEmpty)
        // As the command line reads the session's file.
        let url = try #require(entry.resolveFile())
        var options = SessionBuilder.Options()
        options.read(as: mappings.reading(for: entry))
        #expect(try FormatDetector.importSession(at: url, options: options).channels == session.channels)
    }

    /// Whoever waits for a session is never handed one from before the change, of a calculated field either.
    @MainActor @Test func aFieldAddedWhileTheFileIsReadHasItReadAgain() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        var (reading, reads) = (SessionReading.asInTheFile, 0)
        let session = await LogbookReferences.readCurrent {
            (entry, reading)
        } read: { entry, asked in
            reads += 1
            let read = LogbookReferences.load(entry, as: asked, tracks: nil)
            reading.processing.calculatedFields = [Self.kph]
            return (read, nil)
        }
        #expect(reads == 2 && session?[.aux("kph")] != nil)
    }

    // MARK: - From a video

    /// A video that smooths its own file times its laps on what it smoothed, and in the Logbook they are the file's.
    @Test func aSessionEnteredFromAVideoThatSmoothsHasTheLapsAsRecorded() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let expected = try timedInAHairpin()
        let url = try #require(expected.resolveFile())
        try logbook.remove(id: expected.id)
        var settings = DataInputSettings(smoothingSeconds: 0.8, lapLine: expected.lapTiming?.line)
        settings.lapLine?.halfWidthMeters = 20
        settings.importerID = "racerender-csv"
        let session = try ProjectCompiler.importData(at: url, settings: settings)
        #expect(session.positionsWorkedOn && session.laps.map(\.duration) != expected.laps.map(\.seconds))
        // By a line of the video's own the Logbook does not know, it has none: they stay the video's, and it is due.
        let unknown = try ProjectLogbook.enter(.init(url: url, session: session, car: "Red"), into: logbook).entry
        #expect(unknown.laps.count == session.laps.listed.count)
        #expect(Array(LogbookMappings().due(in: [unknown]).keys) == [unknown.id])
        #expect(!Self.smoothing(0.8).due(in: [unknown]).isEmpty, "nor is it the Logbook's with that smoothing")
        try logbook.remove(id: unknown.id)
        // Counted by the logger, they are read again as recorded.
        let counted = try copy("counted.csv")
        settings = DataInputSettings(smoothingSeconds: 0.8)
        settings.importerID = "racerender-csv"
        let smoothed = try ProjectCompiler.importData(at: counted, settings: settings)
        let entry = try ProjectLogbook.enter(.init(url: counted, session: smoothed), into: logbook).entry
        let plain = try LogbookEntry.make(
            session: FormatDetector.importSession(at: counted), file: counted, importerID: "racerender-csv",
            circuitID: nil)
        #expect(entry.laps == plain.laps && entry.topSpeed == plain.topSpeed && entry.figuresMappingKey == nil)
    }
}
