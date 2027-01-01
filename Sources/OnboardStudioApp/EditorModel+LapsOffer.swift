import Foundation
import MediaKit
import ProjectModel
import SwiftUI

/// The question Use the Logbook's Laps and Sectors… asks when the video's reading of a file is not the Logbook's (#934).
struct LapsOffer: Identifiable {
    let setup: SessionLapSetup
    /// The video it was read from: an answer is about that one.
    let before: Project
    let taking: LapsTaking
    let file: String
    let words: String
    let input: InputID
    var id: InputID { input }
}

/// A data file with laps of its own, and all that whether it can take its session's turns on.
struct LapsOfferKey: Equatable {
    let input: InputID
    let file: URL
    let session: UUID?
    let contents: String?
    let isTimed: Bool
    let follows: Bool
}

// MARK: - Whether it is offered

extension EditorModel {
    func lapsOfferKey(of input: Input) -> LapsOfferKey {
        let settings = input.dataSettings
        let entry = settings?.logbookEntryID.flatMap(logbookEntry)
        return LapsOfferKey(
            input: input.id, file: dataFileURL(of: input), session: entry?.id, contents: entry?.file.contentHash,
            isTimed: entry?.saysWhatTimesIt ?? false, follows: settings?.followsLogbookLaps ?? false)
    }

    /// Takes in which files have laps of their own now. The laps the export sheet remembers are by the numbers the file
    /// had before it began to follow, or an Undo of that: they go.
    func lookAtWhoseLaps() {
        if laps.runs.look(at: project), exportRangeChoice?.mode == "laps" { exportRangeChoice = nil }
    }

    /// Whether the data file `id` can take its session's laps, as far as is known of the file by now.
    func offersLogbookLaps(_ id: InputID) -> Bool { lapsToTake(id) != nil }

    /// The session's, where the file can take them.
    private func lapsToTake(_ id: InputID) -> (entry: LogbookEntry, setup: SessionLapSetup)? {
        guard let entry = project.input(id)?.dataSettings?.logbookEntryID.flatMap(logbookEntry) else { return nil }
        let setup = lapSetup(ofSession: entry.id)
        guard project.canTakeLaps(of: id, from: entry, setup: setup, isItsFile: laps.ownFiles[id] == entry.file),
            let setup
        else { return nil }
        return (entry, setup)
    }

    /// Finds out what the offer of the file shown turns on: what times its session, which an earlier build did not
    /// note, and whether the file is that session's, by its bytes.
    func lookForLapsOffer(_ key: LapsOfferKey) async {
        guard !key.follows, let session = key.session, let entry = logbookEntry(session) else {
            laps.ownFiles[key.input] = nil
            return
        }
        if entry.isTimingUnknown {
            let logbook = LogbookModel.shared
            if !logbook.hasLoaded { logbook.reload() }
            await logbook.lookForTiming(of: session)
        }
        let known = entry.file
        let file = key.file
        guard let stamp = await Task.detached(operation: { FileContents.Stamp(of: file) }).value else {
            laps.ownFiles[key.input] = nil
            return
        }
        if mapping.contents.compare(stamp, with: known) == .unread {
            let hash = await Task.detached(priority: .utility) { try? LogbookEntry.hash(of: file).hex }.value
            mapping.contents.note(hash ?? "", of: stamp)
            // It was told meanwhile that the file is being read, and does not ask again by itself.
            lookForMappingOffers()
        }
        // The look for the mapping's offer may be at the same file.
        var waits = 0
        while mapping.contents.compare(stamp, with: known) == .reading, waits < 600 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            waits += 1
        }
        guard !Task.isCancelled else { return }
        laps.ownFiles[key.input] = mapping.contents.compare(stamp, with: known) == .same ? known : nil
    }
}

// MARK: - Taking it up

extension EditorModel {
    /// Use the Logbook's Laps and Sectors…: the file is read both ways, and what would change is asked about. At once
    /// where nothing does. After the compile under way, as until then the video read is the one before the last edit.
    func offerLogbookLaps(_ id: InputID) {
        guard compileReads == nil, mapping.offer == nil else {
            laps.awaiting = id
            statusMessage = LapsFollowingWording.askedSoon
            return
        }
        guard laps.reading == nil, laps.offer == nil else { return }
        if statusMessage == LapsFollowingWording.askedSoon { statusMessage = nil }
        guard let (entry, setup) = lapsToTake(id), let label = project.input(id)?.label else {
            statusMessage = LapsFollowingWording.askAgain
            return
        }
        laps.reading = id
        let remembered = exportRangeChoice.flatMap { $0.mode == "laps" ? $0.laps : nil }
        let request = LapsTaking.Request(id, setup: setup, timing: entry.lapTiming, remembered: remembered)
        let (before, location, known) = (project, location, reusableLoad ?? loaded)
        // Said only where it takes long enough to wonder.
        let notice = Task { [weak self] in
            try await Task.sleep(for: .milliseconds(500))
            // The half second can be over, and the main thread come to this only after it has come to the outcome.
            try Task.checkCancellation()
            self?.statusMessage = LapsFollowingWording.readingBothWays
        }
        Task { [weak self] in
            let taking = await Task.detached(priority: .userInitiated) {
                try? await LapsTaking.read(request, in: before, location: location, reusing: known)
            }.value
            notice.cancel()
            guard let self else { return }
            laps.reading = nil
            if statusMessage == LapsFollowingWording.readingBothWays { statusMessage = nil }
            guard let taking else {
                statusMessage = LapsFollowingWording.couldNotRead(label)
                return
            }
            let offer = LapsOffer(
                setup: setup, before: before, taking: taking, file: label,
                words: LapsFollowingWording.words(taking.question, file: label, session: entry.nameAndTime), input: id)
            guard isCurrent(offer) else { return }
            // Another question came up meanwhile: this one comes after it.
            guard mapping.offer == nil else {
                laps.awaiting = id
                return
            }
            if taking.question.isEmpty { takeLogbookLaps(offer) } else { laps.offer = offer }
        }
    }

    /// Goes on with what waited for the compile, once no other question is asked.
    func takeAwaitedLapsOffer() {
        guard compileReads == nil, mapping.offer == nil, let id = laps.awaiting else { return }
        laps.awaiting = nil
        guard project.input(id) != nil else {
            if statusMessage == LapsFollowingWording.askedSoon { statusMessage = nil }
            return
        }
        offerLogbookLaps(id)
    }

    /// Whether the video and the Logbook are still what was read: either can change while the question is up. An answer
    /// about others changes nothing, and that is said.
    private func isCurrent(_ offer: LapsOffer) -> Bool {
        let listsTheSame = offer.taking.loaded.logbookListedLaps.allSatisfy { listedLaps(of: $0.key) == $0.value }
        if project == offer.before, lapsToTake(offer.input)?.setup == offer.setup, listsTheSame { return true }
        statusMessage = LapsFollowingWording.askAgain
        return false
    }

    /// Use the Logbook's, as one step of Undo: the file follows, and the laps that the video names keep their place.
    func takeLogbookLaps(_ offer: LapsOffer) {
        guard isCurrent(offer) else { return }
        let choice = exportRangeChoice.flatMap { choice in
            guard choice.mode == "laps" else { return choice }
            return offer.taking.remembered.map { range in
                var carried = choice
                (carried.firstLap, carried.lastLap) = (range.lowerBound, range.upperBound)
                return carried
            }
        }
        // Read already: the compile this begins need not read the file again.
        if compileReads == nil { reusableLoad = offer.taking.loaded }
        edit("Use the Logbook's Laps") { $0 = offer.taking.project }
        // After the edit, with which a range remembered by the numbers before it goes.
        exportRangeChoice = choice
        statusMessage =
            offer.taking.question.isEmpty
            ? LapsFollowingWording.takenAlike(offer.file) : LapsFollowingWording.taken(offer.file)
    }
}

extension ExportRangeChoice {
    var laps: ClosedRange<Int> { min(firstLap, lastLap)...max(firstLap, lastLap) }
}

// MARK: - The views

/// The offer, under the controls that set the laps in the video.
struct UseLogbookLapsRows: View {
    let editor: EditorModel
    let input: Input

    var body: some View {
        if editor.offersLogbookLaps(input.id) {
            Button("Use the Logbook's Laps and Sectors…") { editor.offerLogbookLaps(input.id) }
                .disabled(editor.laps.reading != nil)
                .help("Time and divide this file as its session is in the Logbook, after saying what that changes")
                .accessibilityIdentifier("data.useLogbookLaps")
            Text(LapsFollowingWording.canFollow)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// Asks whether a file is to have the Logbook's laps, saying what that changes.
    func asksWhoseLaps(of editor: EditorModel) -> some View {
        alert(
            "Use the Logbook's laps and sectors?",
            isPresented: Binding(get: { editor.laps.offer != nil }, set: { if !$0 { editor.laps.offer = nil } }),
            presenting: editor.laps.offer
        ) { offer in
            // It replaces a line, gates or names that somebody set here, so Return does not give it (`asksWhichMapping`).
            Button("Use the Logbook's", role: .destructive) { editor.takeLogbookLaps(offer) }
            Button("Cancel", role: .cancel) {}
        } message: { offer in
            Text(offer.words)
        }
    }
}
