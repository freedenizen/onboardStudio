import Foundation
import ProjectModel
import TelemetryKit

// MARK: - A second data file lined up with the first (#562)

extension EditorModel {
    /// The data file another is lined up with: the project's first. `nil` for that file itself, which
    /// the others are lined up with. Not `lapInput`, which follows the selection: selecting the file to
    /// line up made it the lap file, and the menu never showed (#625).
    func alignmentReference(for dataID: InputID) -> Input? {
        guard let first = project.dataInputs.first, first.id != dataID else { return nil }
        return first
    }

    /// The channels the two files both recorded, most telling first.
    func sharedRoles(_ dataID: InputID, _ referenceID: InputID) -> [ChannelRole] {
        guard let session = sessions[dataID], let reference = sessions[referenceID] else { return [] }
        return DataAlignment.sharedRoles(reference, session)
    }

    /// What Line Up with offers for the data file `dataID` (#865), wherever it is asked — the file's
    /// Synchronization, its menu in the sidebar, the Session menu: the file it lines up with and the
    /// channels both recorded, or why there is nothing to line up.
    enum LineUpChoice {
        case ready(reference: Input, roles: [ChannelRole])
        case unavailable(reason: String)
    }

    func lineUpChoice(for dataID: InputID?) -> LineUpChoice {
        guard let dataID, let input = project.input(dataID), input.kind.isData else {
            return .unavailable(reason: "Select a data file to line it up with the video's first data file.")
        }
        guard let reference = alignmentReference(for: dataID) else {
            return .unavailable(
                reason: project.dataInputs.count < 2
                    ? "Add a second data file — an ECU log, a CAN logger — to line it up with \(input.label)."
                    : "\(input.label) is the video's first data file: the others are lined up with it.")
        }
        guard !project.takesLineUpFromLogbook(dataID) else {
            return .unavailable(reason: LoggerFollowingWording.linedUpThere(input.label))
        }
        guard sessions[dataID] != nil, sessions[reference.id] != nil else {
            return .unavailable(reason: "\(input.label) and \(reference.label) are still being read.")
        }
        let roles = sharedRoles(dataID, reference.id)
        guard !roles.isEmpty else {
            // Shared channels that only count up, barely change or hold a few states are left out
            // (#842): they match anywhere.
            return .unavailable(
                reason: "\(input.label) and \(reference.label) record no channel in common that changes enough "
                    + "to line them up by.")
        }
        return .ready(reference: reference, roles: roles)
    }

    /// Slides the file along until `role` reads as it does in `referenceID`'s, as one step of Undo,
    /// and says how well it matched; a match too weak to trust — or resting on too little shared
    /// data (#842) — is said and not applied.
    func lineUp(_ dataID: InputID, with referenceID: InputID, by role: ChannelRole) {
        guard let session = sessions[dataID], let reference = sessions[referenceID],
            let referenceInput = project.input(referenceID), let input = project.input(dataID)
        else { return }
        // As the menu and the rest of the app name it (#865): "front_brake (CAN bus)", never "canbus:…".
        let channel = role.pickerTitle
        statusMessage = "Lining up \(input.label) by \(channel)…"
        Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                DataAlignment.align(session, to: reference, by: role)
            }.value
            guard let result else {
                let spans = [session[role], reference[role]].map { channel -> Double in
                    guard let first = channel?.firstTime, let last = channel?.lastTime else { return 0 }
                    return last - first
                }
                statusMessage =
                    (spans.min() ?? 0) < DataAlignment.defaultMinimumOverlap
                    ? Self.tooLittleData(channel, shared: spans.min() ?? 0, needed: DataAlignment.defaultMinimumOverlap)
                    : "\(input.label) and \(referenceInput.label) cannot be lined up by \(channel): one of them "
                        + "barely changes. Try another channel, or set the offset by hand."
                return
            }
            let match = String(format: "%.2f", result.score)
            guard result.hasEnoughOverlap else {
                statusMessage = Self.tooLittleData(channel, shared: result.overlap, needed: result.minimumOverlap)
                return
            }
            guard result.isConfident else {
                statusMessage =
                    "No clear match by \(channel) (best \(match)); nothing was moved. Try another channel, or set "
                    + "the offset by hand."
                return
            }
            let sync = SyncSettings(
                startPositionInInput: referenceInput.sync.startPositionInInput - result.offset,
                offsetInProject: referenceInput.sync.offsetInProject, playSpeed: referenceInput.sync.playSpeed)
            updateInput(dataID, name: "Line Up Data File") { $0.sync = sync }
            // Against the other file's start, not the raw clock offset: two files keeping clock time
            // differ by months of seconds (#842).
            let shift = String(format: "%.2f", abs(result.begins))
            let word = result.begins >= 0 ? "after" : "before"
            noteStep(
                "Lined up by \(channel): \(input.label) begins \(shift) s \(word) \(referenceInput.label) "
                    + "(match \(match)).")
        }
    }

    /// Why nothing moved when the files share too little of the channel for any match to mean
    /// something (#842).
    static func tooLittleData(_ channel: String, shared: Double, needed: Double) -> String {
        "Too little data to line up by \(channel): the files share only \(String(format: "%.1f", max(shared, 0))) s "
            + "of it, and a match needs \(String(format: "%.0f", needed)) s to be trusted. Nothing was moved; set the "
            + "offset by hand."
    }
}
