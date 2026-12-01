import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #753 through the files: an entry whose top speed and distance were read before they left out
/// the stretches its GPS cannot be trusted in is read again from its file, and comes to what the
/// file gives when it is added now. One that could not differ is not read; one whose file is gone
/// keeps what it has.
@Suite("Reading an old entry's figures again (#753)", .serialized)
struct FigureReadingAgainTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "figures-\(UUID().uuidString)")

    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }

    /// A drive round a 100 m circle at 56 mph, ten rows a second for a minute, as a plain CSV. With
    /// `jump`, one position 20 m out at 30 s and the speed reading 120 mph from 27 to 29.5 s.
    func csv(jump: Bool) throws -> URL {
        var lines = ["timestamp,lat,lon,mph"]
        for index in 0..<600 {
            let time = Double(index) / 10
            let angle = 25 * time / 100
            let north = 100 * sin(angle)
            var east = 100 * (1 - cos(angle))
            if jump, index == 300 { east += 20 }
            let mph = jump && time >= 27 && time <= 29.5 ? 120.0 : 56
            let stamp = String(format: "00:%02d:%05.2f", Int(time) / 60, time.truncatingRemainder(dividingBy: 60))
            let lat = 38 + north / 110_540
            let lon = -122 + east / (111_320 * cos(38 * Double.pi / 180))
            lines.append(String(format: "%@,%.8f,%.8f,%.1f", stamp, lat, lon, mph))
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: jump ? "jump.csv" : "clean.csv")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// The file entered now, and the same entry put back to what a build before #753 wrote.
    func entries(jump: Bool) throws -> (old: LogbookEntry, fresh: LogbookEntry) {
        let url = try csv(jump: jump)
        let session = try FormatDetector.importSession(at: url)
        let fresh = try LogbookEntry.make(
            session: session, file: url, importerID: GenericCSVImporter.id, circuitID: nil)
        var old = fresh
        old.topSpeed = session[.speed]?.maxValue
        old.distanceMeters = session[.distance].flatMap { channel in
            channel.maxValue.flatMap { high in channel.minValue.map { high - $0 } }
        }
        old.gps?.unsoundStretches = []
        old.gps?.distanceFromPositions = false
        old.figuresMeasurement = 0
        old.notes = "Cold tyres."
        try logbook.save(old)
        return (old, fresh)
    }

    @Test func anEntryWithABadStretchComesToTheCorrectedFigures() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (old, fresh) = try entries(jump: true)
        #expect(!(old.gps?.jumps.isEmpty ?? true) && old.needsFigureReading)
        #expect((old.topSpeed ?? 0) > 50, "120 mph, as it was shown")
        #expect(fresh.topSpeed.map { abs($0 - 56 * 0.44704) < 0.01 } == true, "56 mph, read around the jump")

        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.topSpeed == fresh.topSpeed && read.distanceMeters == fresh.distanceMeters)
        #expect(read.gps == fresh.gps && read.laps == fresh.laps)
        #expect(read.figuresMeasurement == LogbookEntry.figuresMeasurement && !read.needsFigureReading)
        #expect(read.notes == "Cold tyres.", "what the driver wrote is still there")
        // Asked again, there is nothing left to do.
        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        #expect(logbook.entry(id: old.id)?.topSpeed == read.topSpeed)

        // And the Season sums the corrected distance.
        let season = SeasonSummary.make(entries: [read], year: SeasonSummary.year(of: read))
        #expect(season.distanceMeters == read.distanceMeters)
        #expect((season.distanceMeters ?? 0) < (old.distanceMeters ?? 0))
    }

    @Test func anEntryWithoutJumpsIsNotReadAgain() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, _) = try entries(jump: false)
        #expect(old.gps?.jumps.isEmpty == true && !old.needsFigureReading)
        old.topSpeed = 1
        try logbook.save(old)
        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        #expect(logbook.entry(id: old.id)?.topSpeed == 1, "not read: its file was left alone")
    }

    @Test func anEntryWhoseFileIsGoneKeepsItsFigures() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, _) = try entries(jump: true)
        old.file.path = "/nowhere/session.csv"
        old.file.bookmark = nil
        try logbook.save(old)
        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook) == [old.id])
        let kept = try #require(logbook.entry(id: old.id))
        #expect(kept.topSpeed == old.topSpeed && kept.distanceMeters == old.distanceMeters)
        #expect(kept.needsFigureReading, "read when the file is back")
    }
}
