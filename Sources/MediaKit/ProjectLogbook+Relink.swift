import Foundation
import ProjectModel
import TelemetryKit

/// Whose drive a file chosen with Relink… is (#993), by what the files themselves say and never by their names.
extension ProjectLogbook {
    /// Two exports of one drive begin with the same reading.
    public enum SameBeginning {
        /// One reading of a GPS that gives one a second, which is also how finely GPX and TCX are stamped.
        public static let seconds = 1.0
        /// More than any format rounds a position by, and less than lies between two cars.
        public static let meters = 5.0
    }

    /// Whether two logs begin together: at the same time by the clock, and in the same place at the later of the two
    /// beginnings. Not when one of them has no clock or no position to tell it by.
    ///
    /// Laps are not looked at: a drive exported again after its finish line was corrected is still that drive.
    static func beginTogether(_ one: TelemetrySession, _ other: TelemetrySession) -> Bool {
        guard let first = Beginning(one), let second = Beginning(other) else { return false }
        guard abs(first.epoch - second.epoch) <= SameBeginning.seconds else { return false }
        let moment = max(first.epoch, second.epoch)
        guard let here = first.place(at: moment), let there = second.place(at: moment) else { return false }
        return DerivedChannels.distance(lat1: here.0, lon1: here.1, lat2: there.0, lon2: there.1)
            <= SameBeginning.meters
    }

    /// The first fix of a log.
    private struct Beginning {
        let epoch: Double
        let session: TelemetrySession
        let latitude: Channel
        let longitude: Channel

        init?(_ session: TelemetrySession) {
            guard let latitude = session[.latitude], let longitude = session[.longitude],
                let first = latitude.firstTime, let epoch = session.epoch(forSessionTime: first)
            else { return nil }
            (self.epoch, self.session, self.latitude, self.longitude) = (epoch, session, latitude, longitude)
        }

        func place(at epoch: Double) -> (Double, Double)? {
            guard let time = session.sessionTime(forEpoch: epoch), let north = latitude.value(at: time),
                let east = longitude.value(at: time)
            else { return nil }
            return (north, east)
        }
    }

    /// Which session the file at `url` is, chosen for a data input that is the session `current` and whose file was at
    /// `old`. Reads files whole, so not on the main thread.
    ///
    /// A session this Logbook does not have cannot be compared with, so the input stays with it for the file it was
    /// and for no other. Else what the Logbook has of the very file comes first. Then the two drives are compared: with the session's file
    /// where that is still to be found, and by what the Logbook wrote down of it (#465), as a file is mostly relinked
    /// because it is gone.
    public static func session(
        ofRelinked url: URL, standingInFor old: URL, of current: UUID?, in logbook: Logbook
    ) -> RelinkedSession {
        let entry = current.flatMap(logbook.entry(id:))
        let match = FileContents.match(url, session: entry?.file, old: old)
        // The file it was, of an input that had already left its session, says nothing of one.
        if match == .session || (match == .asBefore && current != nil) { return .same(match) }
        if let hash = try? LogbookEntry.hash(of: url).hex, let known = logbook.entry(forContentHash: hash) {
            return known.file.contentHash == hash ? .another(known.id) : .otherLogger(of: known.id)
        }
        let mappings = logbook.mappings()
        if let entry {
            var settings = entry.readingSettings(mappings.reading(for: entry))
            // Another export is another format.
            settings.importerID = nil
            if let read = try? ProjectCompiler.importData(at: url, settings: settings),
                isSameDrive(read, at: url, as: entry, mappings: mappings)
            {
                return .same(.other)
            }
        }
        // As a file added to a video is looked for.
        guard let read = try? ProjectCompiler.importData(at: url, settings: DataInputSettings()),
            let record = try? record(of: read, at: url), let twin = logbook.entry(sameSessionAs: record)
        else { return .none }
        return .anotherAsExport(twin.id)
    }

    private static func isSameDrive(
        _ read: TelemetrySession, at url: URL, as entry: LogbookEntry, mappings: LogbookMappings
    ) -> Bool {
        // Another file can lie where the session's was: the one just chosen, for one.
        if let file = entry.resolveFile(), entry.file.isFile(at: file),
            let own = try? ProjectCompiler.importData(
                at: file, settings: entry.readingSettings(mappings.reading(for: entry))),
            beginTogether(read, own)
        {
            return true
        }
        return (try? record(of: read, at: url)).map(entry.isSameSession(as:)) ?? false
    }

    private static func record(of session: TelemetrySession, at url: URL) throws -> LogbookEntry {
        try LogbookEntry.make(session: session, file: url, importerID: "", circuitID: nil)
    }
}
