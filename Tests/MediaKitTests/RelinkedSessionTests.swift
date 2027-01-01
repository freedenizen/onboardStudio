import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #993: whose session a file chosen with Relink… is, by what the files say. Every drive here is invented: round a
/// circle of 200 m, at one speed.
@Suite("Whose drive a relinked file is (#993)")
struct RelinkedSessionTests {
    struct Drive {
        /// Seconds since 1970 of the first reading.
        var start = 1_893_578_400.0
        var seconds = 120.0
        var speed = 30.0
        /// Metres east of where the first car begins.
        var aside = 0.0
        /// When each lap begins, in seconds from the start.
        var laps: [Double] = [0, 42, 84]
        var note = ""

        func place(at time: Double) -> (latitude: Double, longitude: Double) {
            let angle = time * speed / 200
            let (north, east) = (200 * sin(angle), 200 * (1 - cos(angle)) + aside)
            return (45 + north / 111_195, -122 + east / (111_195 * cos(45 * Double.pi / 180)))
        }

        /// As RaceChrono writes it, five readings a second, each to the seventh decimal of a degree.
        var csv: String {
            var lines = [
                "This file is created using RaceChrono Pro v9.1.3 ( http://racechrono.com/ ).", "Format,3",
                "Session title,\"Invented\"", "Session type,Lap timing", "Track name,\"Invented\"",
                "Driver name,\"\"", "Created,01/01/2030,10:00", "Note,\"\(note)\"", "",
                "timestamp,fragment_id,lap_number,elapsed_time,distance_traveled,latitude,longitude,speed",
                "unix time,,,s,m,deg,deg,m/s", ",,,,,100: gps,100: gps,100: gps",
            ]
            for index in 0...Int(seconds * 5) {
                let time = Double(index) / 5
                let (latitude, longitude) = place(at: time)
                let lap = laps.lastIndex { $0 <= time }.map { $0 + 1 } ?? 1
                lines.append(
                    String(
                        format: "%.2f,0,%d,%.2f,%.1f,%.7f,%.7f,%.1f", start + time, lap, time, time * speed, latitude,
                        longitude, speed))
            }
            return lines.joined(separator: "\n") + "\n"
        }

        /// As another app exports it: a point a second, stamped in whole seconds, and no laps.
        var gpx: String {
            let points = (0...Int(seconds)).map { second in
                let (latitude, longitude) = place(at: Double(second))
                let when = Date(timeIntervalSince1970: (start + Double(second)).rounded(.down))
                return String(
                    format: "<trkpt lat=\"%.6f\" lon=\"%.6f\"><time>\(when.ISO8601Format())</time></trkpt>", latitude,
                    longitude)
            }
            return "<?xml version=\"1.0\"?><gpx version=\"1.1\" creator=\"t\"><trk><trkseg>"
                + points.joined(separator: "\n") + "</trkseg></trk></gpx>"
        }
    }

    /// A folder with a Logbook in it, and the files written there.
    struct Place {
        let folder = FileManager.default.temporaryDirectory.appending(path: "relinked-\(UUID().uuidString)")
        var logbook: Logbook { Logbook(directory: folder.appending(path: "Logbook")) }

        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

        func write(_ text: String, _ name: String) throws -> URL {
            let url = folder.appending(path: name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        func enter(_ url: URL) throws -> LogbookEntry {
            let request = ProjectLogbook.Request(url: url, session: try FormatDetector.importSession(at: url))
            guard
                case .entered(let enrolment) = try ProjectLogbook.file(
                    request, as: nil, thisSession: nil, into: logbook)
            else { throw CancellationError() }
            return enrolment.entry
        }

        func whose(_ url: URL, insteadOf old: URL, of entry: LogbookEntry?) -> RelinkedSession {
            ProjectLogbook.session(ofRelinked: url, standingInFor: old, of: entry?.id, in: logbook)
        }

        func remove() { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - The same drive

    @Test func anotherExportOfTheDriveIsItsSessionWhileItsFileIsThere() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive().csv, "own.csv")
        let entry = try place.enter(own)
        // The video's own copy is gone, the Logbook's is not.
        let gone = place.folder.appending(path: "gone.csv")
        #expect(place.whose(try place.write(Drive().gpx, "other.gpx"), insteadOf: gone, of: entry) == .same(.other))
        // A finish line corrected since: every lap is another, and the drive is not.
        let corrected = try place.write(Drive(laps: [0, 39.4, 81.4]).csv, "corrected.csv")
        #expect(place.whose(corrected, insteadOf: gone, of: entry) == .same(.other))
        // And the very file, elsewhere and under another name.
        let moved = try place.write(Drive().csv, "moved.csv")
        #expect(place.whose(moved, insteadOf: gone, of: entry) == .same(.session))
    }

    @Test func withItsFileGoneAnExportIsToldByWhatTheLogbookWroteDown() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive().csv, "own.csv")
        let entry = try place.enter(own)
        try FileManager.default.removeItem(at: own)
        let again = try place.write(Drive(note: "exported again").csv, "again.csv")
        #expect(place.whose(again, insteadOf: own, of: entry) == .same(.other))
        // The same name, and not the same drive.
        let next = Drive(start: Drive().start + 3600, seconds: 90).csv
        let elsewhere = try place.write(next, "elsewhere/own.csv")
        #expect(place.whose(elsewhere, insteadOf: own, of: entry) == .unknown)
        // Nor does it become the session's by lying where the session's file was.
        _ = try place.write(next, "own.csv")
        let gone = place.folder.appending(path: "gone.csv")
        #expect(place.whose(elsewhere, insteadOf: gone, of: entry) == .unknown)
    }

    /// Of a session this Logbook does not have, and the file it was gone: its name is all there is, and says nothing.
    @Test func aNameAloneKeepsNoSession() throws {
        let place = try Place()
        defer { place.remove() }
        func whose(_ url: URL, insteadOf old: URL) -> RelinkedSession {
            ProjectLogbook.session(ofRelinked: url, standingInFor: old, of: UUID(), in: place.logbook)
        }
        let old = try place.write(Drive().csv, "log.csv")
        // While it is there its bytes tell, whatever the name.
        #expect(whose(try place.write(Drive().csv, "copy.csv"), insteadOf: old) == .same(.asBefore))
        let other = try place.write(Drive(start: Drive().start + 86_400).csv, "another day/log.csv")
        #expect(whose(other, insteadOf: old) == .unknown)
        try FileManager.default.removeItem(at: old)
        #expect(whose(other, insteadOf: old) == .unknown)
    }

    /// As long, as far and on the same day, with no lap to tell them apart: what the Logbook wrote down is alike, and
    /// the files are not.
    @Test func twoOutingsAlikeInLengthAreToldApartByTheirFiles() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive(laps: []).csv, "own.csv")
        let entry = try place.enter(own)
        let gone = place.folder.appending(path: "gone.csv")
        let next = try place.write(Drive(start: Drive().start + 1800, laps: []).csv, "next.csv")
        let record = try LogbookEntry.make(
            session: FormatDetector.importSession(at: next), file: next, importerID: "", circuitID: nil)
        #expect(entry.isSameSession(as: record))
        #expect(place.whose(next, insteadOf: gone, of: entry) == .none)
        // Nor does an input that had left its session go with it for that.
        #expect(place.whose(next, insteadOf: gone, of: nil) == .unknown)
    }

    // MARK: - Another drive

    /// On the same track at the same time, by the clock: each is told by what the tolerances are for.
    @Test func anotherCarAndTheNextOutingAreOtherDrives() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive().csv, "own.csv")
        let entry = try place.enter(own)
        let gone = place.folder.appending(path: "gone.csv")
        let others = [
            // Beside it, started by the same signal.
            Drive(speed: 29, aside: 3), Drive(start: Drive().start + 2, speed: 31),
            Drive(start: Drive().start + 1800, seconds: 100), Drive(start: Drive().start + 86_400, speed: 30.5),
        ]
        for (index, other) in others.enumerated() {
            #expect(
                place.whose(try place.write(other.csv, "other-\(index).csv"), insteadOf: gone, of: entry) == .none,
                "\(index)")
        }
        #expect(place.whose(try place.write("not a log", "broken.csv"), insteadOf: gone, of: entry) == .unknown)
    }

    /// What the tolerances let through and what not.
    @Test func twoLogsOfOneDriveHaveTheCarInOnePlaceThroughout() throws {
        let place = try Place()
        defer { place.remove() }
        func read(_ text: String, _ name: String = UUID().uuidString + ".csv") throws -> TelemetrySession {
            try FormatDetector.importSession(at: try place.write(text, name))
        }
        func trimmed(_ readings: Range<Int>) throws -> TelemetrySession {
            let lines = Drive().csv.components(separatedBy: "\n")
            return try read(
                (lines[..<12] + lines[12...][(12 + readings.lowerBound)..<(12 + readings.upperBound)])
                    .joined(separator: "\n"))
        }
        let csv = try read(Drive().csv)
        #expect(ProjectLogbook.compareDrives(csv, try read(Drive(aside: 4).csv)) == .same)
        #expect(ProjectLogbook.compareDrives(csv, try read(Drive(aside: 9).csv)) == .different)
        // Exported without its first 40 seconds, or its last.
        #expect(ProjectLogbook.compareDrives(csv, try trimmed(200..<600)) == .same)
        #expect(ProjectLogbook.compareDrives(try trimmed(0..<400), csv) == .same)
        // The one without its first 90 and the other without its last: too little in common to say that they are one.
        #expect(ProjectLogbook.compareDrives(try trimmed(450..<600), try trimmed(0..<500)) == .different)
        // Stamped in whole seconds, 0.7 s behind: 21 m on at every reading.
        let late = Drive(start: Drive().start + 0.7)
        let gpx = try read(late.gpx, "late.gpx")
        #expect(abs(try #require(gpx.epoch(forSessionTime: 0)) - Drive().start) < 0.01)
        #expect(ProjectLogbook.compareDrives(try read(late.csv), gpx) == .same)
        #expect(ProjectLogbook.compareDrives(csv, try read(Drive(start: Drive().start + 1.3).csv)) == .different)
        // With no clock nothing says that they are, and the date in a file's header is none.
        for name in ["racerender-basic.csv", "session.vbo"] {
            let undated = try FormatDetector.importSession(at: WhoseFileTests.fixtures.appending(path: name))
            #expect(ProjectLogbook.compareDrives(csv, undated) == .untold, "\(name)")
        }
    }

    // MARK: - Another session the Logbook has

    @Test func aDriveTheLogbookHasIsItsSession() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive().csv, "own.csv")
        let entry = try place.enter(own)
        let second = Drive(start: Drive().start + 7200, seconds: 100, speed: 25, laps: [0, 50])
        let other = try place.enter(try place.write(second.csv, "second.csv"))
        #expect(other.id != entry.id)
        let copy = try place.write(second.csv, "copy.csv")
        #expect(place.whose(copy, insteadOf: own, of: entry) == .another(other.id))
        var again = second
        again.note = "exported again"
        #expect(
            place.whose(try place.write(again.csv, "again.csv"), insteadOf: own, of: entry)
                == .anotherAsExport(other.id))
        // Kept on a session as another logger's, it is no session of its own.
        let ecu = try place.write(Drive(start: Drive().start + 9000, speed: 20).csv, "ecu.csv")
        try ProjectLogbook.join(ecu, importerID: nil, to: other.id, logbook: place.logbook)
        #expect(place.whose(ecu, insteadOf: own, of: entry) == .otherLogger(of: other.id))
        // An input that had left its session finds it again by its file.
        #expect(place.whose(own, insteadOf: copy, of: nil) == .another(entry.id))
    }

    // MARK: - Where a file is, either way round

    @Test func aPathIsOnlyWrittenForTheFileItself() throws {
        let place = try Place()
        defer { place.remove() }
        let own = try place.write(Drive().csv, "own.csv")
        let entry = try place.enter(own)
        let input = Input(
            label: "own", source: MediaReference(path: own.path), kind: .data(DataInputSettings()))
        #expect(ProjectLogbook.relinkedURL(for: entry.id, of: input, logbook: place.logbook) != nil)
        var relinked = input
        relinked.changeDataSettings { $0.mappingDetached = true }
        #expect(ProjectLogbook.relinkedURL(for: entry.id, of: relinked, logbook: place.logbook) == nil)
        // Another file where the session's was is not given to a video for it.
        try FileManager.default.removeItem(at: own)
        _ = try place.write(Drive(start: Drive().start + 3600).csv, "own.csv")
        #expect(ProjectLogbook.relinkedURL(for: entry.id, of: input, logbook: place.logbook) == nil)

        // And the session does not learn the place of another drive, nor of another export, whatever its name.
        try FileManager.default.removeItem(at: own)
        let before = place.logbook.entry(id: entry.id)
        for text in [Drive(start: Drive().start + 3600).csv, Drive(note: "again").csv] {
            let url = try place.write(text, "elsewhere/own.csv")
            #expect(!ProjectLogbook.relink(entryID: entry.id, to: url, logbook: place.logbook))
        }
        #expect(place.logbook.entry(id: entry.id) == before)
        let moved = try place.write(Drive().csv, "elsewhere/moved.csv")
        #expect(ProjectLogbook.relink(entryID: entry.id, to: moved, logbook: place.logbook))
        #expect(place.logbook.entry(id: entry.id)?.file.path == moved.path)
    }

    @Test func anotherLoggersFileIsFoundByItsBytesAndNotItsName() throws {
        let place = try Place()
        defer { place.remove() }
        let entry = try place.enter(try place.write(Drive().csv, "own.csv"))
        let ecu = try place.write(Drive(speed: 20).csv, "ecu.csv")
        try ProjectLogbook.join(ecu, importerID: nil, to: entry.id, logbook: place.logbook)
        try FileManager.default.removeItem(at: ecu)
        let another = try place.write(Drive(speed: 21).csv, "elsewhere/ecu.csv")
        #expect(!ProjectLogbook.relinkFurtherFile(of: entry.id, to: another, logbook: place.logbook))
        #expect(place.logbook.entry(id: entry.id)?.furtherFiles.first?.path == ecu.path)
        let moved = try place.write(Drive(speed: 20).csv, "elsewhere/moved.csv")
        #expect(ProjectLogbook.relinkFurtherFile(of: entry.id, to: moved, logbook: place.logbook))
    }
}
