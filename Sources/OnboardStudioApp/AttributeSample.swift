import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The session of the Logbook whose file the Attributes window reads, for what the file offers and
/// what its import came to (#932). A day's log takes seconds to read and longer to measure, so both
/// are done off the main thread, once for a file, and the window draws from what is kept here.
@MainActor @Observable final class AttributeSample {
    enum State: Equatable {
        /// There is no session to read: a car nobody has driven yet, or an empty Logbook.
        case none
        case reading
        /// No file of the sessions asked for is where it was.
        case missing
        /// The file is there and could not be read.
        case unreadable
        case ready
    }

    private(set) var state: State = .none
    /// The session read, or the first of those whose files are missing.
    private(set) var entry: LogbookEntry?
    /// What its file offers with no mapping at all: what "from the data" means.
    private(set) var columns = AttributeColumns()
    /// The session through the mapping in force for it, for the import report. `nil` while it is
    /// read, or when the mapping keeps it from being read.
    private(set) var session: TelemetrySession?
    /// What is said of its channels with no names, with the mapping in force.
    private(set) var notice: String?
    @ObservationIgnored private var measured: LogbookEntry?

    /// What a reading depends on: when it changes, the sample is read again. Not the mapping's display
    /// units alone — those read nothing, and find everything kept.
    struct Request: Equatable {
        var ids: [UUID]
        var files: [LogbookEntry.SourceFile]
        var own: [AttributeMappingTable]
        var mappings: LogbookMappings

        init(_ candidates: [LogbookEntry], mappings: LogbookMappings) {
            ids = candidates.map(\.id)
            files = candidates.map(\.file)
            own = candidates.map(\.ownMapping)
            self.mappings = mappings
        }
    }

    /// Reads the first of `candidates` whose file is there.
    func read(_ candidates: [LogbookEntry], model: LogbookModel) async {
        guard let first = candidates.first else { return clear(.none, entry: nil) }
        // The one session asked for may be on a volume to mount; a car's others are not worth one each.
        let mounting = candidates.count == 1
        let found = await Task.detached(priority: .userInitiated) {
            candidates.first { $0.resolveFile(mounting: mounting) != nil }
        }.value
        guard !Task.isCancelled else { return }
        guard let found else { return clear(.missing, entry: first) }
        if entry?.id != found.id || state != .ready { clear(.reading, entry: found) }
        entry = found
        let inForce = await model.session(for: found)
        guard !Task.isCancelled else { return }
        if measured?.id != found.id || measured?.file != found.file {
            guard let columns = await Self.measure(found, unmapped: inForce) else {
                if !Task.isCancelled { clear(.unreadable, entry: found) }
                return
            }
            guard !Task.isCancelled else { return }
            self.columns = columns
            measured = found
        }
        let notice = await Task.detached(priority: .userInitiated) {
            inForce.flatMap { UnnamedChannels.notice(for: $0) }
        }.value
        guard !Task.isCancelled else { return }
        session = inForce
        self.notice = notice
        state = .ready
    }

    private static func measure(_ entry: LogbookEntry, unmapped: TelemetrySession?) async -> AttributeColumns? {
        let tracks = TrackLibrary.app
        return await Task.detached(priority: .userInitiated) {
            // Read once when nothing is mapped: the session in force is then the data's own.
            let session =
                unmapped.flatMap { $0.mappingKey.isEmpty ? $0 : nil }
                ?? LogbookReferences.load(entry, mapping: AttributeMappingTable(), tracks: tracks)
            return session.map(AttributeColumns.init(measuring:))
        }.value
    }

    private func clear(_ state: State, entry: LogbookEntry?) {
        self.state = state
        self.entry = entry
        columns = AttributeColumns()
        session = nil
        notice = nil
        measured = nil
    }
}

extension LogbookEntry {
    /// "Sonoma Raceway, 12 Oct 2026 at 10:40": a session named where there is no table to tell it by.
    var nameAndTime: String {
        guard let shown = shownWhen else { return circuitTitle }
        let when = shown.date.formatted(date: .abbreviated, time: shown.hasTime ? .shortened : .omitted)
        return "\(circuitTitle), \(when)"
    }
}
