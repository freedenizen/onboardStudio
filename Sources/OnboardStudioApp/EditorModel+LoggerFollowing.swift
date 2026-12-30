import Foundation
import MediaKit
import ProjectModel

// MARK: - The files of a session's other loggers, lined up as they are in the Logbook (#936)

extension EditorModel {
    /// The Logbook's record of a file that is another logger's of a session, on that session.
    func loggerRecord(of input: Input) -> LogbookEntry.SourceFile? {
        guard let settings = input.dataSettings, settings.isOtherLogger,
            let entry = settings.joinedLogbookEntryID.flatMap(logbookEntry)
        else { return nil }
        return entry.furtherFile(for: dataFileURL(of: input))
    }

    /// Takes the Logbook's line-up of every logger's file that follows it: after every compile and when the Logbook
    /// changes, as with the clips (`followLogbook()`), and no step of Undo either.
    func followLoggers() {
        guard project.dataInputs.contains(where: { $0.dataSettings?.followsLogbookLineUp == true }) else { return }
        var moves: [LoggerMove] = []
        let before = document.project
        document.apply(nil, name: "Follow the Logbook's Line-Up") { project in
            moves = project.followLoggers { loggerRecord(of: $0)?.lineUp }
        }
        guard document.project != before else { return }
        syncFromDocument()
        let added = following.added.clips(saves: document.saves)
        let changed = document.project.dataInputs.filter { before.input($0.id) != $0 }.map(\.id)
        // Files added since the last save have marked it already, and Undo of that is back to the file.
        if !changed.allSatisfy(added.contains) { markEdited() }
        if let line = LoggerFollowingWording.followed(moves, label: { project.input($0)?.label }) {
            // Of a file just added it comes after what was said of adding it, which nobody has read yet.
            let isNew = moves.allSatisfy { $0.seconds == nil && added.contains($0.input) }
            statusMessage = [isNew ? statusMessage : nil, line].compactMap(\.self).joined(separator: " ")
        }
    }

    /// How the Logbook has the files that follow it lined up, for `LogbookFollower` to tell when it says another thing.
    var loggersDue: [InputID: LoggerLineUp] {
        Dictionary(
            project.dataInputs.compactMap { input in
                guard input.dataSettings?.followsLogbookLineUp == true else { return nil }
                return loggerRecord(of: input)?.lineUp.map { (input.id, $0) }
            }
        ) { first, _ in first }
    }

    /// How a logger's file is lined up, for its inspector.
    func loggerStanding(of input: Input) -> LoggerLineUpStanding {
        guard let settings = input.dataSettings else { return .own }
        let record = loggerRecord(of: input)
        return LoggerLineUpStanding(settings, isInLogbook: record != nil, lineUp: record?.lineUp)
    }

    /// What the inspector's pop-up offers of a data file: nothing for one that is no other logger's of a session, or in
    /// a video without that session's own file, beside which it would lie.
    func lineUpSources(of input: Input) -> [ProcessingSource] {
        guard project.ownFile(besideLogger: input.id) != nil else { return [] }
        return loggerStanding(of: input).source.choices(canFollow: mapping.sessionFiles[input.id] != nil)
    }

    /// Has a logger's file lie as its session has it in the Logbook, or as this video says: one step of Undo.
    func chooseLineUp(_ source: ProcessingSource, for id: InputID) {
        guard let input = project.input(id), loggerStanding(of: input).source != source else { return }
        switch source {
        case .logbook:
            let lineUp = loggerRecord(of: input)?.lineUp
            // The other halves of a file nobody has answered for follow with it: this is the answer.
            let ids = project.unansweredLineUps(with: id)
            followLineUp(
                ids.isEmpty ? [id] : ids, lineUp,
                saying: LoggerFollowingWording.follows(input.label, isLinedUp: lineUp != nil))
        case .own:
            edit(LoggerFollowingWording.undoOwn) { $0.useOwnLineUp(id) }
            noteStep(LoggerFollowingWording.isOwn(input.label))
        case .kept: return
        }
    }

    /// The files of the session's other loggers that are lined up with its own, into a new video of it: each beside
    /// that file as the Logbook has it, and read as the session is. Part of adding the session's own file.
    func addSessionLoggers(of entry: LogbookEntry) {
        var missing: [String] = []
        for file in entry.linedUpFiles {
            guard let url = file.resolve() else {
                missing.append(URL(fileURLWithPath: file.path).lastPathComponent)
                continue
            }
            var settings = DataInputSettings()
            settings.importerID = file.importerID
            settings.joinedLogbookEntryID = entry.id
            if project.newDataFollowsLogbook { settings.logbookMapping = mappingInForce(for: entry) }
            if let processing = processingInForce(for: entry) { settings.followProcessing(processing) }
            (settings.followsLogbookLineUp, settings.logbookLineUp) = (true, file.lineUp)
            let input = Input(
                label: url.deletingPathExtension().lastPathComponent,
                source: MediaReference.make(for: url, relativeTo: fileURL), kind: .data(settings))
            edit("Add Data") { $0.inputs.append(input) }
            noteAdded(input.id, isData: true)
            following.addedData.insert(input.id)
            following.added.add([input.id], saves: document.saves)
            following.byHand.watch(document.project)
        }
        if let line = LoggerFollowingWording.missing(missing) { statusMessage = line }
    }
}
