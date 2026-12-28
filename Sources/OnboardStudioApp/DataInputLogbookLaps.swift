import ProjectModel
import SwiftUI
import TelemetryKit

/// The inspector of a data file that has its laps from its session in the Logbook (#934): what they are, and the way
/// to where they are changed. Controls that set them here would be put back by the next change there.
extension DataInputInspector {
    /// The session whose laps the file has; `nil` for one with laps of its own, also while nothing times its session.
    var lapsSession: LogbookEntry? { editor.lapsSession(of: input.id) }

    /// Whether the video keeps the copy it has, as what is kept for the session's circuit cannot be read.
    private var isCircuitUnreadable: Bool { lapsSession != nil && editor.lapSetup(of: input.id) == nil }

    /// The session that is to time the file and that nothing times yet.
    private var untimedSession: LogbookEntry? {
        guard settings.followsLogbookLaps, lapsSession == nil else { return nil }
        return settings.logbookEntryID.flatMap(editor.logbookEntry)
    }

    @ViewBuilder var lapsSection: some View {
        Section("Laps") {
            timingPicker
                // On a row that is always there: a section hands its modifiers on to each of its rows.
                .task(id: editor.lapsOfferKey(of: input)) {
                    await editor.lookForLapsOffer(editor.lapsOfferKey(of: input))
                }
            if settings.timesRuns {
                runLines
                if lapsSession != nil {
                    caption(isCircuitUnreadable ? LapsFollowingWording.unreadable : LapsFollowingWording.followsRuns)
                }
            } else if let session = lapsSession {
                logbookRow("Laps timed by", session.timingWords(search: .foundNothing))
                    .accessibilityIdentifier("data.lapsTimedBy")
                EditTimingInLogbookButton(session: session.id)
                caption(isCircuitUnreadable ? LapsFollowingWording.unreadable : LapsFollowingWording.followsHere)
            } else {
                lapLineControls
                if let session = untimedSession {
                    EditTimingInLogbookButton(session: session.id)
                    caption(
                        session.isTimingUnknown
                            ? LapsFollowingWording.unknown
                            : editor.circuitRights(of: input.id).canSave
                                ? LapsFollowingWording.nothingYetAtCircuit : LapsFollowingWording.nothingYet
                    )
                    .accessibilityIdentifier("data.nothingTimesIt")
                }
            }
            UseLogbookLapsRows(editor: editor, input: input)
            lapList
            performanceToggle
        }
    }

    /// What the Logbook says of the file, read as one. A `LabeledContent` combined into one element is read by its
    /// title alone on macOS 27, so the row is given its words.
    func logbookRow(_ title: String, _ words: String) -> some View {
        LabeledContent(title) { Text(words).multilineTextAlignment(.trailing) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title): \(words)")
    }

    /// Runs keep the split they have here, as the Logbook keeps none for them.
    var sectorsAreTheLogbooks: Bool { !settings.timesRuns && lapsSession != nil }

    /// The circuit and its configuration, as the session has them.
    @ViewBuilder func logbookTrack(_ session: LogbookEntry) -> some View {
        if session.circuitID == nil {
            caption("The Logbook has this session at no circuit the app knows.")
        } else {
            LabeledContent("Circuit") { Text(session.title).multilineTextAlignment(.trailing) }
            LabeledContent("Configuration") { Text(session.configuration ?? "The usual layout") }
        }
        caption("The circuit is the session's in the Logbook.")
        exportTrackButton
    }

    /// The names of the circuit's turns, to read.
    @ViewBuilder var logbookCorners: some View {
        let corners = editor.corners(for: input.id)
        let names = editor.cornerNames(for: input.id)
        if !corners.isEmpty {
            DisclosureGroup(
                "\(corners.count) \(settings.turnsSetByHand ? "set" : "found")", isExpanded: $showCorners
            ) {
                ForEach(Array(corners.enumerated()), id: \.offset) { index, corner in
                    LabeledContent("Corner \(index + 1)") {
                        HStack {
                            Text(corner.turnsRight ? "right" : "left").foregroundStyle(.secondary)
                            Text(index < names.count ? names[index].label : "\(index + 1)")
                        }
                    }
                }
            }
        }
        caption(
            corners.isEmpty
                ? "No corners were found in this file."
                : "The names are the circuit's, given to its turns with Name Turns… on its card in the Logbook.")
    }

    func caption(_ words: String) -> some View {
        Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
