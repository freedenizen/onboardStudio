import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// Whose drive a file chosen with Relink… is (#993), by what the files themselves say and never by their names.
extension ProjectLogbook {
    /// What makes two logs one drive: the car in the same place all through the time that both have.
    public enum SameDrive {
        /// More than any format rounds a position by, and less than two cars keep to for a whole session.
        public static let meters = 5.0
        /// Some formats stamp their readings in whole seconds, so one clock may be that much behind the other.
        public static let clockSeconds = 1.0
        /// At how many moments they are compared, spread over the time both have.
        public static let moments = 10
        /// How much of the shorter log both have to have. A log trimmed at its start or its end is still that drive.
        public static let sharedPart = 0.5
    }

    enum DriveComparison { case same, different, untold }

    /// Whether two logs are one drive; `untold` when one of them has no clock or no position to tell it by.
    ///
    /// Laps are not looked at: a drive exported again after its finish line was corrected is still that drive.
    static func compareDrives(_ one: TelemetrySession, _ other: TelemetrySession) -> DriveComparison {
        guard let one = Path(one), let other = Path(other) else { return .untold }
        let from = max(one.clock.lowerBound, other.clock.lowerBound)
        let length = min(one.clock.upperBound, other.clock.upperBound) - from
        let shorter = min(one.clock.upperBound - one.clock.lowerBound, other.clock.upperBound - other.clock.lowerBound)
        guard length >= shorter * SameDrive.sharedPart else { return .different }
        let moments = (0..<SameDrive.moments).map {
            from + length * (Double($0) + 0.5) / Double(SameDrive.moments)
        }
        // One clock is behind the other by the same amount throughout.
        let isOne = stride(from: -SameDrive.clockSeconds, through: SameDrive.clockSeconds, by: 0.1).contains { behind in
            moments.allSatisfy { one.meters(at: $0, from: other, at: $0 + behind) <= SameDrive.meters }
        }
        return isOne ? .same : .different
    }

    /// Where a log has the car, by the clock.
    private struct Path {
        let clock: ClosedRange<Double>
        private let session: TelemetrySession
        private let latitude: Channel
        private let longitude: Channel

        init?(_ session: TelemetrySession) {
            // These date a log in their header, when the file was made: to the minute, or by the clock on the wall.
            let isDatedByHeader = [RaceChronoCSVImporter.displayName, VBOImporter.displayName]
                .contains(session.info.sourceFormat)
            guard session.timesAreEpoch || !isDatedByHeader, let latitude = session[.latitude],
                let longitude = session[.longitude], let first = latitude.firstTime, let last = latitude.lastTime,
                let start = session.epoch(forSessionTime: first), let end = session.epoch(forSessionTime: last),
                start < end, longitude.firstTime != nil
            else { return nil }
            (clock, self.session, self.latitude, self.longitude) = (start...end, session, latitude, longitude)
        }

        func meters(at moment: Double, from other: Path, at theirs: Double) -> Double {
            guard let here = place(at: moment), let there = other.place(at: theirs) else { return .infinity }
            return DerivedChannels.distance(lat1: here.0, lon1: here.1, lat2: there.0, lon2: there.1)
        }

        private func place(at epoch: Double) -> (Double, Double)? {
            guard let time = session.sessionTime(forEpoch: epoch), let north = latitude.value(at: time),
                let east = longitude.value(at: time)
            else { return nil }
            return (north, east)
        }
    }

    /// Which session the file at `url` is, chosen for a data input that is the session `current` and whose file was at
    /// `old`. Reads files whole, so not on the main thread.
    ///
    /// The very bytes come first: the session's, the file's it was, and those of any other session. Then the drive is
    /// compared with the session's, and with any other that the Logbook wrote down alike (#465). A session this
    /// Logbook does not have cannot be compared with, so without the file it was nothing says that it still is that.
    public static func session(
        ofRelinked url: URL, standingInFor old: URL, of current: UUID?, in logbook: Logbook
    ) -> RelinkedSession {
        let entry = current.flatMap(logbook.entry(id:))
        switch FileContents.match(url, session: entry?.file, old: old) {
        case .session: return .same(.session)
        // With the file it was gone, this is by the name alone. Of an input that had already left its session it says
        // nothing of one.
        case .asBefore where current != nil && FileContents.Stamp(of: old) != nil: return .same(.asBefore)
        case .asBefore, .other: break
        }
        if let hash = try? LogbookEntry.hash(of: url).hex, let known = logbook.entry(forContentHash: hash) {
            return known.file.contentHash == hash ? .another(known.id) : .otherLogger(of: known.id)
        }
        let mappings = logbook.mappings()
        var isAnother = false
        if let entry {
            var settings = entry.readingSettings(mappings.reading(for: entry))
            // Another export is another format.
            settings.importerID = nil
            if let read = try? ProjectCompiler.importData(at: url, settings: settings) {
                switch compare(read, at: url, with: entry, mappings: mappings) {
                case .same: return .same(.other)
                case .different: isAnother = true
                case .untold: break
                }
            }
        }
        // As a file added to a video is looked for.
        if let read = try? ProjectCompiler.importData(at: url, settings: DataInputSettings()),
            var record = try? record(of: read, at: url)
        {
            // Its own session has been compared with already.
            record.id = current ?? record.id
            if let twin = logbook.entry(sameSessionAs: record),
                compare(read, at: url, with: twin, mappings: mappings) != .different
            {
                return .anotherAsExport(twin.id)
            }
        }
        return isAnother ? .none : .unknown
    }

    /// The drive of `read` with that of `entry`: by the files where the session's is there and both can be compared,
    /// and only else by what the Logbook wrote down of it (#465), which two drives alike in length can share.
    private static func compare(
        _ read: TelemetrySession, at url: URL, with entry: LogbookEntry, mappings: LogbookMappings
    ) -> DriveComparison {
        // Another file can lie where the session's was: the one just chosen, for one.
        if let file = entry.resolveFile(), entry.file.isFile(at: file),
            let own = try? ProjectCompiler.importData(
                at: file, settings: entry.readingSettings(mappings.reading(for: entry)))
        {
            let told = compareDrives(read, own)
            if told != .untold { return told }
        }
        return (try? record(of: read, at: url)).map(entry.isSameSession(as:)) == true ? .same : .untold
    }

    private static func record(of session: TelemetrySession, at url: URL) throws -> LogbookEntry {
        try LogbookEntry.make(session: session, file: url, importerID: "", circuitID: nil)
    }
}
