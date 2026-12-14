import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

/// Data files added to a project that has data already, waiting for the user to say whose each is
/// (#841): another logger of this session, a new session, another logger of a session the Logbook
/// has, or not to be added. One sheet for every file added at once, a row each.
struct WhoseFileRequest: Identifiable {
    let id = UUID()
    var rows: [WhoseFileRow]
    /// "Test Circuit, 31 Dec 2025": the session *This Session* means; `nil` when the project's first
    /// data file is not in the Logbook, and the answer is not offered.
    let thisSession: String?
    /// The cars the Logbook knows, to file a new session under without retyping.
    let knownCars: [String]
    /// The files added with these that need no question: they wait for the answers and go into the
    /// project with them, one step of Undo with what follows them (#867); Cancel adds these alone.
    var unasked: [URL] = []
    /// The files came from the Logbook: a session added to the project (#869).
    var fromLogbook = false

    /// Whether every row has what its answer needs: a session chosen for *Another Session*.
    var isComplete: Bool { rows.allSatisfy { $0.answer != .anotherSession || $0.session != nil } }

    /// How many files the answers add.
    var adding: Int { rows.filter { $0.answer != .dontAdd }.count }
}

/// One file in the question, and the answer the user gave it so far.
struct WhoseFileRow: Identifiable {
    let id = UUID()
    let url: URL
    /// What was proposed from the clocks; the answer starts as this.
    let proposal: WhoseFile
    var answer: WhoseFile
    /// The car a new session is filed under, shown and changeable.
    var car: String
    /// The session chosen for *Another Session in the Logbook*.
    var session: UUID?
    /// Why the proposal is what it is: when the file ran against when this session did.
    let clockNote: String
    /// The sessions it may belong to, that day's first.
    let sameDay: [LogbookEntry]
    let otherSessions: [LogbookEntry]

    var name: String { url.lastPathComponent }

    /// The owner the answer gives the file; `nil` for a file not to be added.
    var owner: ProjectLogbook.Owner? {
        switch answer {
        case .thisSession: .thisSession
        case .newSession: .newSession(car: car.trimmingCharacters(in: .whitespaces))
        case .anotherSession: session.map { .session($0) }
        case .dontAdd: nil
        }
    }
}

extension EditorModel {
    /// Reads the files (their bytes, whether the Logbook knows them, their clocks) away from the
    /// main thread and asks about those that need a question in one sheet. Those that need none —
    /// the project's first data file, a file the Logbook knows, one that cannot be read — are added
    /// at once when nothing is asked, and with the answers when something is (#867). A file from the
    /// Logbook is asked about as any other when the Logbook no longer knows it (#853, #869).
    func askWhoseFiles(_ files: [URL], projectHasData: Bool, fromLogbook: Bool = false) {
        let note = files.count == 1 ? "Reading \(files[0].lastPathComponent)…" : "Reading \(files.count) data files…"
        statusMessage = note
        let logbook = AppLogbook.shared
        let first = project.dataInputs.first
        let firstClock = first.flatMap { sessions[$0.id] }.flatMap(ProjectLogbook.clock(of:))
        let firstURL = first.map(dataFileURL(of:))
        let (remembered, joined) = (first?.dataSettings?.logbookEntryID, first?.dataSettings?.joinedLogbookEntryID)
        // Added and not entered yet: it will be, before any file kept with its session.
        let firstIsPending = first.map { first in pendingLogbook.contains { $0.id == first.id } } ?? false
        Task {
            let (readings, existing, firstReading, entries) = await Task.detached {
                let readings = files.map { url in (url, try? ProjectLogbook.read(url, logbook: logbook)) }
                let existing = ProjectLogbook.sessionOfFirstFile(
                    entryID: remembered, joinedTo: joined, at: firstURL, logbook: logbook)
                let firstReading =
                    existing == nil && firstIsPending
                    ? firstURL.flatMap { try? ProjectLogbook.read($0, logbook: logbook) } : nil
                return (readings, existing, firstReading, logbook.entries())
            }.value
            // The session *This Session* means: the first data file's, when the Logbook has it or
            // will have it by the time the answers are carried out; else none, and it is not offered.
            let thisSession: ThisSession? =
                if let existing {
                    .existing(existing)
                } else if projectHasData {
                    firstIsPending ? ThisSession(firstReading) : nil
                } else {
                    ThisSession(readings.first?.1)
                }
            if statusMessage == note { statusMessage = nil }
            presentWhoseFiles(
                readings,
                WhoseFileContext(
                    projectHasData: projectHasData, firstClock: firstClock, thisSession: thisSession, entries: entries,
                    fromLogbook: fromLogbook))
        }
    }

    /// The session of the project's first data file, as the question names it.
    enum ThisSession {
        /// In the Logbook now.
        case existing(LogbookEntry)
        /// To be entered from the file named, before the files kept with it.
        case toBeEntered(String)

        /// Whatever a first file about to be added will be: the session the Logbook knows it as, a
        /// session once it is entered, or — unreadable — none.
        init?(_ reading: ProjectLogbook.Reading?) {
            guard let reading, ProjectLogbook.willBeASession(reading) else { return nil }
            self = reading.known.map { .existing($0) } ?? .toBeEntered(reading.url.lastPathComponent)
        }

        var title: String {
            switch self {
            case .existing(let entry): EditorModel.sessionTitle(entry)
            case .toBeEntered(let name): "the session of \(name)"
            }
        }

        var car: String? { if case .existing(let entry) = self { entry.car } else { nil } }
    }

    /// What the question is asked against.
    struct WhoseFileContext {
        let projectHasData: Bool
        let firstClock: ClosedRange<Double>?
        let thisSession: ThisSession?
        let entries: [LogbookEntry]
        let fromLogbook: Bool
    }

    private func presentWhoseFiles(_ readings: [(URL, ProjectLogbook.Reading?)], _ context: WhoseFileContext) {
        // With no data yet, the first file is the project's first, and its clock is the session's.
        let firstClock = context.projectHasData ? context.firstClock : readings.first?.1?.clock
        let thisSession = context.thisSession
        let car = project.details.car.isEmpty ? thisSession?.car ?? "" : project.details.car
        var rows: [WhoseFileRow] = []
        var unasked: [URL] = []
        for (index, (url, reading)) in readings.enumerated() {
            let isFirst = !context.projectHasData && index == 0
            guard let reading, !isFirst, ProjectLogbook.asks(about: reading, projectHasData: true) else {
                unasked.append(url)
                continue
            }
            var proposal = WhoseFile.proposal(file: reading.clock, first: firstClock)
            if proposal == .thisSession, thisSession == nil { proposal = .newSession }
            let near = WhoseFile.sessions(near: reading.date, in: context.entries)
            rows.append(
                WhoseFileRow(
                    url: url, proposal: proposal, answer: proposal, car: car, session: near.sameDay.first?.id,
                    clockNote: Self.clockNote(file: reading.clock, first: firstClock, proposal: proposal),
                    sameDay: near.sameDay, otherSessions: near.others))
        }
        guard !rows.isEmpty else {
            addingFiles { unasked.forEach { addDataInput(at: $0, fromLogbook: context.fromLogbook) } }
            return
        }
        whoseFileRequest = WhoseFileRequest(
            rows: rows, thisSession: thisSession?.title, knownCars: LogbookModel.shared.knownCars, unasked: unasked,
            fromLogbook: context.fromLogbook)
    }

    /// The sheet's Add: each file the answers keep is added, to be filed as answered once it has
    /// loaded. Cancel adds none and leaves nothing to undo.
    func addAnswered(_ request: WhoseFileRequest) {
        whoseFileRequest = nil
        // With the files that needed no question, first, as one addition (#867).
        addingFiles {
            request.unasked.forEach { addDataInput(at: $0, fromLogbook: request.fromLogbook) }
            for row in request.rows {
                guard let owner = row.owner else { continue }
                addDataInput(at: row.url, owner: owner)
            }
        }
        let left = request.rows.filter { $0.answer == .dontAdd }.map(\.name)
        if !left.isEmpty { statusMessage = "Left \(left.formatted(.list(type: .and))) out of the project." }
    }

    /// The sheet's Cancel: none of the files asked about, and the files that needed no question
    /// all the same, as one addition.
    func cancelWhoseFiles(_ request: WhoseFileRequest) {
        whoseFileRequest = nil
        addingFiles { request.unasked.forEach { addDataInput(at: $0, fromLogbook: request.fromLogbook) } }
        statusMessage =
            request.unasked.isEmpty
            ? "Added no data files."
            : "Left \(request.rows.map(\.name).formatted(.list(type: .and))) out of the project."
    }

    /// "Test Circuit, 31 Dec 2025, GR86".
    static func sessionTitle(_ entry: LogbookEntry) -> String {
        var parts = [entry.circuitTitle]
        if let shown = entry.shownWhen {
            parts.append(shown.date.formatted(date: .abbreviated, time: shown.hasTime ? .shortened : .omitted))
        }
        if !entry.car.isEmpty { parts.append(entry.car) }
        return parts.joined(separator: ", ")
    }

    /// Why the proposal is what it is, in a line under the file's name.
    static func clockNote(file: ClosedRange<Double>?, first: ClosedRange<Double>?, proposal: WhoseFile) -> String {
        guard let file else { return "The file has no clock to say when it was recorded." }
        let start = Date(timeIntervalSince1970: file.lowerBound)
        let end = Date(timeIntervalSince1970: file.upperBound)
        let range = (start..<max(end, start.addingTimeInterval(1))).formatted(date: .abbreviated, time: .shortened)
        guard first != nil else { return "Recorded \(range)." }
        return proposal == .thisSession
            ? "Recorded \(range), while this session's file was recording."
            : "Recorded \(range), not while this session's file was recording."
    }
}
