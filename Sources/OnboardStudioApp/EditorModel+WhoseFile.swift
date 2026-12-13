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
    /// main thread, adds at once those that need no question — the project's first data file, a
    /// file the Logbook knows, one that cannot be read — and asks about the rest in one sheet.
    func askWhoseFiles(_ files: [URL], projectHasData: Bool) {
        statusMessage =
            files.count == 1 ? "Reading \(files[0].lastPathComponent)…" : "Reading \(files.count) data files…"
        let logbook = AppLogbook.shared
        let first = project.dataInputs.first
        let firstClock = first.flatMap { sessions[$0.id] }.flatMap(ProjectLogbook.clock(of:))
        let firstURL = first.map(dataFileURL(of:))
        let remembered = first?.dataSettings?.logbookEntryID
        Task {
            let (readings, thisSession, entries) = await Task.detached {
                let readings = files.map { url in (url, try? ProjectLogbook.read(url, logbook: logbook)) }
                let thisSession =
                    remembered.flatMap { logbook.entry(id: $0) }
                    ?? firstURL.flatMap { try? LogbookEntry.hash(of: $0).hex }.flatMap {
                        logbook.entry(forContentHash: $0)
                    }
                return (readings, thisSession, logbook.entries())
            }.value
            presentWhoseFiles(
                readings, projectHasData: projectHasData, firstClock: firstClock, thisSession: thisSession,
                entries: entries)
        }
    }

    private func presentWhoseFiles(
        _ readings: [(URL, ProjectLogbook.Reading?)], projectHasData: Bool, firstClock: ClosedRange<Double>?,
        thisSession: LogbookEntry?, entries: [LogbookEntry]
    ) {
        // With no data yet, the first file is the project's first, and its clock is the session's.
        let firstClock = projectHasData ? firstClock : readings.first?.1?.clock
        let thisSessionTitle: String? =
            if let thisSession { Self.sessionTitle(thisSession) } else if !projectHasData {
                "this project's first file"
            } else { nil }
        let car = project.details.car.isEmpty ? thisSession?.car ?? "" : project.details.car
        var rows: [WhoseFileRow] = []
        for (index, (url, reading)) in readings.enumerated() {
            let isFirst = !projectHasData && index == 0
            guard let reading, !isFirst, ProjectLogbook.asks(about: reading, projectHasData: true) else {
                addDataInput(at: url)
                continue
            }
            var proposal = WhoseFile.proposal(file: reading.clock, first: firstClock)
            if proposal == .thisSession, thisSessionTitle == nil { proposal = .newSession }
            let near = WhoseFile.sessions(near: reading.date, in: entries)
            rows.append(
                WhoseFileRow(
                    url: url, proposal: proposal, answer: proposal, car: car, session: near.sameDay.first?.id,
                    clockNote: Self.clockNote(file: reading.clock, first: firstClock, proposal: proposal),
                    sameDay: near.sameDay, otherSessions: near.others))
        }
        guard !rows.isEmpty else { return }
        statusMessage = nil
        whoseFileRequest = WhoseFileRequest(
            rows: rows, thisSession: thisSessionTitle, knownCars: LogbookModel.shared.knownCars)
    }

    /// The sheet's Add: each file the answers keep is added, to be filed as answered once it has
    /// loaded. Cancel adds none and leaves nothing to undo.
    func addAnswered(_ request: WhoseFileRequest) {
        whoseFileRequest = nil
        for row in request.rows {
            guard let owner = row.owner else { continue }
            addDataInput(at: row.url, owner: owner)
        }
        let left = request.rows.filter { $0.answer == .dontAdd }.map(\.name)
        if !left.isEmpty, request.adding == 0 {
            statusMessage = "Added no data files."
        } else if !left.isEmpty {
            statusMessage = "Left \(left.formatted(.list(type: .and))) out of the project."
        }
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
