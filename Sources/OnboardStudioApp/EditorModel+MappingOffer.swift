import Foundation
import ProjectModel
import SwiftUI
import TelemetryKit

/// The question Follow the Logbook's Mapping… asks when the video's mapping of a file is not the Logbook's
/// (#933).
struct MappingOffer: Identifiable {
    let input: InputID
    let sessionID: UUID
    let question: MappingQuestion
    let words: String
    /// Asked where it was chosen: in the Attributes window, or the video's own.
    let isInWindow: Bool
    var id: InputID { input }
}

/// What the driver chose for a data file: to take up the offer, or an answer to the question it asked.
enum MappingAnswer {
    case ask(inWindow: Bool)
    case keep(MappingOffer)
    case take(MappingOffer)
}

extension EditorModel {
    /// Which data files are the very file the Logbook has as a session, or as another of its loggers', and which
    /// of those have a mapping of their own and could follow the Logbook's. Looked up after every compile, and when the Logbook changes.
    func lookForMappingOffers() {
        var (files, found): ([InputID: UUID], [InputID: UUID]) = ([:], [:])
        for input in project.dataInputs {
            guard let settings = input.dataSettings, let entry = settings.settingsSessionID.flatMap(logbookEntry),
                isWhole(entry, input)
            else { continue }
            files[input.id] = entry.id
            if settings.canFollowMapping(isArchive: isArchive(input)) { found[input.id] = entry.id }
        }
        if files != mapping.sessionFiles { mapping.sessionFiles = files }
        if found != mapping.offered { mapping.offered = found }
        dropUnofferedAnswers()
    }

    /// Another export of the session has other columns: what is mapped in the one says nothing of the other.
    /// A copy of the same file elsewhere is told by its bytes, and is looked for again once those are read.
    private func isWhole(_ entry: LogbookEntry, _ input: Input) -> Bool {
        // One relinked to another file is the session's again by its bytes alone.
        let isRelinked = input.dataSettings.map { $0.mappingDetached || $0.processingDetached } ?? false
        guard let known = record(of: input, on: entry) else { return false }
        if !isRelinked, isFile(known, input) { return true }
        let url = dataFileURL(of: input)
        guard let stamp = FileContents.Stamp(of: url) else { return false }
        let answer = mapping.contents.compare(stamp, with: known)
        if answer == .unread {
            Task { [weak self] in
                let hash = await Task.detached(priority: .utility) { try? LogbookEntry.hash(of: url).hex }.value
                self?.mapping.contents.note(hash ?? "", of: stamp)
                self?.lookForMappingOffers()
            }
        }
        return answer == .same
    }

    /// What the Logbook has of the file on the session: its own file's record, or another logger's.
    func record(of input: Input, on entry: LogbookEntry) -> LogbookEntry.SourceFile? {
        input.dataSettings?.isOtherLogger == true ? entry.furtherFile(for: dataFileURL(of: input)) : entry.file
    }

    /// A session's file has just been added: whether it is read otherwise than the Logbook reads it is said.
    func notePassedOver(_ id: InputID) {
        guard let input = project.input(id) else { return }
        mapping.passedOver.note(id, in: project, isArchive: isArchive(input))
    }

    private func isArchive(_ input: Input) -> Bool {
        dataFileURL(of: input).pathExtension.lowercased() == "rcz"
    }

    /// Follow the Logbook's Mapping…: at once when the video is read and shown the same either way, else the
    /// question which of the two to keep. After the compile under way, which may bring in a lap of another
    /// session to ask about.
    func offerToFollowMapping(_ id: InputID, inWindow: Bool = false) {
        answerMapping(id, .ask(inWindow: inWindow))
    }

    /// Does what was chosen for a file with the video read as it is now: at once, or when the compile under way
    /// is done, as until then `loaded` is of the video before the last edit.
    func answerMapping(_ id: InputID, _ answer: MappingAnswer) {
        guard compileReads == nil else {
            mapping.awaiting.wait(answer, for: id)
            statusMessage = MappingWording.askedSoon
            return
        }
        if statusMessage == MappingWording.askedSoon { statusMessage = nil }
        switch answer {
        case .ask(let inWindow): askToFollowMapping(id, inWindow: inWindow)
        case .keep(let offer): keepOwnMapping(offer)
        case .take(let offer): takeLogbookMapping(offer)
        }
    }

    /// Goes on with what waits: one may start a compile, or ask a question, and the rest waits for that.
    func takeAwaitedAnswers() {
        dropUnofferedAnswers()
        while compileReads == nil, mapping.offer == nil, let next = mapping.awaiting.next() {
            answerMapping(next.file, next.answer)
        }
        takeAwaitedLapsOffer()
    }

    /// What waits for a file that was removed is forgotten without a word. For one that is still there and can
    /// follow no more, the driver is told that nothing was done.
    private func dropUnofferedAnswers() {
        guard !mapping.awaiting.isEmpty else { return }
        if mapping.awaiting.dropUnoffered(in: project, offered: Set(mapping.offered.keys)) {
            statusMessage = MappingWording.askAgain
        } else if mapping.awaiting.isEmpty, statusMessage == MappingWording.askedSoon {
            statusMessage = nil
        }
    }

    /// The question is answered, or not to be. Another that waits comes once its sheet has gone.
    func dismissMappingOffer() {
        mapping.offer = nil
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.takeAwaitedAnswers()
        }
    }

    private func askToFollowMapping(_ id: InputID, inWindow: Bool) {
        guard let label = project.input(id)?.label, let entry = mapping.offered[id].flatMap(logbookEntry) else {
            statusMessage = MappingWording.askAgain
            return
        }
        guard let mappings = LogbookGlance.shared.mappings else {
            statusMessage = "The Logbook's cars could not be read, so there is no mapping to follow."
            return
        }
        guard let question = questionToFollow(id, entry: entry, mappings) else {
            return followMapping(of: entry.id, id, inWindow: inWindow)
        }
        mapping.offer = MappingOffer(
            input: id, sessionID: entry.id, question: question,
            words: MappingWording.words(
                question, file: label, session: entry.nameAndTime,
                laps: question.laps.compactMap { logbookEntry($0)?.nameAndTime }),
            isInWindow: inWindow)
    }

    /// What following would change now: in the file itself, and in the laps the video draws from other sessions.
    private func questionToFollow(
        _ id: InputID, entry: LogbookEntry, _ mappings: LogbookMappings
    ) -> MappingQuestion? {
        guard let settings = project.input(id)?.dataSettings else { return nil }
        let here = project.mappingResolver(for: settings, allSessions: mappings.allSessions).folded
        let laps = loaded?.lapsReadAnew(ifFollows: id) { session in
            // A lap of its own session is read as whichever answer leaves that.
            (logbookEntry(session).map { [mappings.inForce(for: $0)] } ?? []) + (session == entry.id ? [here] : [])
        }
        return mappings.questionToFollow(here, entry: entry, laps: laps ?? [])
    }

    /// Whether the question answered is still the one there is: the mapping can be changed while it is up, in
    /// the Attributes window or the Logbook. An answer to another question changes nothing, and that is said.
    private func isCurrent(_ offer: MappingOffer) -> Bool {
        if let entry = logbookEntry(offer.sessionID), mapping.offered[offer.input] == offer.sessionID,
            let mappings = LogbookGlance.shared.mappings,
            questionToFollow(offer.input, entry: entry, mappings) == offer.question
        {
            return true
        }
        statusMessage = MappingWording.askAgain
        return false
    }

    /// Keep This Video's Mapping: the session takes it, as a step of the mappings' Undo, and the video
    /// follows. When the Logbook could not take it the video does not follow: it would be read another way.
    private func keepOwnMapping(_ offer: MappingOffer) {
        guard isCurrent(offer), let edit = offer.question.keeping(on: offer.sessionID),
            let settings = project.input(offer.input)?.dataSettings
        else { return }
        LogbookModel.shared.changeMappings([edit])
        let mappings = LogbookModel.shared.mappings
        let here = project.mappingResolver(for: settings, allSessions: mappings.allSessions).folded
        guard let now = logbookEntry(offer.sessionID), mappings.questionToFollow(here, entry: now) == nil else {
            statusMessage =
                "The Logbook could not take this video's mapping, so the video keeps it and does not follow the "
                + "Logbook."
            return
        }
        followMapping(of: offer.sessionID, offer.input, inWindow: offer.isInWindow, kept: offer.question)
    }

    /// Use the Logbook's: the file is read and shown as the Logbook has it.
    private func takeLogbookMapping(_ offer: MappingOffer) {
        guard isCurrent(offer) else { return }
        followMapping(of: offer.sessionID, offer.input, inWindow: offer.isInWindow)
    }

    private func followMapping(
        of sessionID: UUID, _ id: InputID, inWindow: Bool, kept question: MappingQuestion? = nil
    ) {
        guard let entry = logbookEntry(sessionID), let label = project.input(id)?.label,
            let copy = mappingInForce(for: entry)
        else { return }
        edit("Follow the Logbook's Mapping") { $0.followMapping(id, copy: copy) }
        lookForMappingOffers()
        statusMessage =
            question.map { MappingWording.kept($0, file: label, session: entry.nameAndTime) }
            ?? MappingWording.follows(label, session: entry.nameAndTime)
        guard inWindow else { return }
        // The file's own level is gone from the window: on to where it is mapped now.
        let subject = AttributeSubject(entry)
        AttributeWindowRouter.shared.request = .init(subject: subject, scope: subject.openingScope, tab: .attributes)
    }
}

extension View {
    /// Asks which mapping to keep, in the window where the offer was taken up.
    func asksWhichMapping(of editor: EditorModel?, inWindow: Bool) -> some View {
        let offer = editor?.mapping.offer.flatMap { $0.isInWindow == inWindow ? $0 : nil }
        return alert(
            "Follow the Logbook's mapping?",
            isPresented: Binding(get: { offer != nil }, set: { if !$0 { editor?.dismissMappingOffer() } }),
            presenting: offer
        ) { offer in
            // Either answer replaces a mapping somebody made, the session's or this video's, so Return gives
            // neither: an alert has no default button when all but Cancel are destructive. Taking the first one's
            // shortcut away does not do that, and Return on Cancel takes Escape from it.
            if offer.question.canKeep {
                Button("Keep This Video's Mapping", role: .destructive) {
                    editor?.answerMapping(offer.input, .keep(offer))
                }
            }
            Button(
                offer.question.roles.isEmpty ? "Follow the Logbook's Mapping" : "Use the Logbook's", role: .destructive
            ) {
                editor?.answerMapping(offer.input, .take(offer))
            }
            Button("Cancel", role: .cancel) {}
        } message: { offer in
            Text(offer.words)
        }
    }
}
