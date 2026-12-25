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

extension EditorModel {
    /// Which data files with a mapping of their own could follow the Logbook's: those whose very file the
    /// Logbook has as a session. Looked up after every compile, and when the Logbook changes.
    func lookForMappingOffers() {
        var found: [InputID: UUID] = [:]
        for input in project.dataInputs {
            guard let settings = input.dataSettings, settings.canFollowMapping(isArchive: isArchive(input)),
                let entry = settings.logbookEntryID.flatMap(logbookEntry), isWhole(entry, input)
            else { continue }
            found[input.id] = entry.id
        }
        if found != mapping.offered { mapping.offered = found }
    }

    /// Another export of the session has other columns: what is mapped in the one says nothing of the other.
    /// A copy of the same file elsewhere is told by its length.
    private func isWhole(_ entry: LogbookEntry, _ input: Input) -> Bool {
        if isFile(of: entry, input) { return true }
        let size = try? dataFileURL(of: input).resourceValues(forKeys: [.fileSizeKey]).fileSize
        return size == entry.file.byteCount
    }

    private func isArchive(_ input: Input) -> Bool {
        dataFileURL(of: input).pathExtension.lowercased() == "rcz"
    }

    /// Follow the Logbook's Mapping…: at once when the file is read and shown the same either way, else the
    /// question which of the two to keep.
    func offerToFollowMapping(_ id: InputID, inWindow: Bool = false) {
        guard let input = project.input(id), let settings = input.dataSettings,
            let entry = mapping.offered[id].flatMap(logbookEntry)
        else { return }
        guard let mappings = LogbookGlance.shared.mappings else {
            statusMessage = "The Logbook's cars could not be read, so there is no mapping to follow."
            return
        }
        let here = project.mappingResolver(for: settings, allSessions: mappings.allSessions).folded
        guard let question = mappings.questionToFollow(here, entry: entry) else {
            return followMapping(of: entry.id, id, inWindow: inWindow)
        }
        mapping.offer = MappingOffer(
            input: id, sessionID: entry.id, question: question,
            words: MappingWording.words(question, file: input.label, session: entry.nameAndTime),
            isInWindow: inWindow)
    }

    /// Keep This Video's Mapping: the session takes it, as a step of the mappings' Undo, and the video
    /// follows. When the Logbook could not take it the video does not follow: it would be read another way.
    func keepOwnMapping(_ offer: MappingOffer) {
        guard let own = offer.question.own, let entry = logbookEntry(offer.sessionID),
            let settings = project.input(offer.input)?.dataSettings
        else { return }
        LogbookModel.shared.changeMappings([
            LogbookMappingEdit(at: .session(entry.id), from: entry.ownMapping, to: own)
        ])
        let mappings = LogbookModel.shared.mappings
        let here = project.mappingResolver(for: settings, allSessions: mappings.allSessions).folded
        guard let now = logbookEntry(offer.sessionID), mappings.questionToFollow(here, entry: now) == nil else {
            statusMessage =
                "The Logbook could not take this video's mapping, so the video keeps it and does not follow the "
                + "Logbook."
            return
        }
        followMapping(of: offer.sessionID, offer.input, inWindow: offer.isInWindow)
    }

    /// Use the Logbook's: the file is read and shown as the Logbook has it.
    func takeLogbookMapping(_ offer: MappingOffer) {
        followMapping(of: offer.sessionID, offer.input, inWindow: offer.isInWindow)
    }

    private func followMapping(of sessionID: UUID, _ id: InputID, inWindow: Bool) {
        guard let entry = logbookEntry(sessionID), let label = project.input(id)?.label else { return }
        let copy = mappingInForce(for: entry)
        edit("Follow the Logbook's Mapping") { $0.followMapping(id, copy: copy) }
        lookForMappingOffers()
        statusMessage = MappingWording.follows(label, session: entry.nameAndTime)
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
            isPresented: Binding(get: { offer != nil }, set: { if !$0 { editor?.mapping.offer = nil } }),
            presenting: offer
        ) { offer in
            if offer.question.own != nil {
                Button("Keep This Video's Mapping") { editor?.keepOwnMapping(offer) }
                    .keyboardShortcut(.defaultAction)
            }
            Button("Use the Logbook's") { editor?.takeLogbookMapping(offer) }
            // Return never changes the video: it keeps its mapping, or nothing happens.
            Button("Cancel", role: .cancel) {}
                .keyboardShortcut(offer.question.own != nil ? .cancelAction : .defaultAction)
        } message: { offer in
            Text(offer.words)
        }
    }
}
