import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Where the time went (#321): one lap of a session, that of the video in front or one of the
/// Logbook's, read against a reference —
/// the best lap, the fastest rolling lap, the optimal lap spliced from the best sectors, another
/// lap, or a lap of another data file — as the top opportunities with what to try, and every
/// corner in a table. Selecting a corner, or Show Me, moves the playhead there.
///
/// A window beside the document rather than an inspector section: a corner table needs width,
/// and the inspector is a column. It follows the front document the way the attribute window
/// does, through `ActiveEditor`.
struct CoachingWindow: View {
    static let windowID = "coaching"

    private var active = ActiveEditor.shared
    private var target = CoachingTarget.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    /// The walkthrough or every corner (#458), as `CoachingContent` reads it.
    @AppStorage("coaching.mode", store: UITestSupport.paneDefaults) private var mode = CoachingMode.walkthrough

    /// The coaching of the session in `video`, or in the one in front. It ticks the Logbook's *Be coached through
    /// a lap*, as Coach… there does at the same moment (#864).
    static func open(_ openWindow: OpenWindowAction, video: EditorModel? = nil) {
        if let video, ActiveEditor.shared.editor !== video { ActiveEditor.shared.editor = video }
        if let editor = ActiveEditor.shared.editor {
            let source = ProjectCoachingSource(editor: editor)
            LogbookChecklist.noteCoaching(
                reading: source.input,
                hasCompleteLap: source.session.map { $0.laps.contains(where: \.isComplete) } ?? true)
        }
        CoachingTarget.shared.showFrontProject()
        openWindow(id: windowID)
    }

    /// A logbook session's coaching, with no project needed (#396).
    static func open(_ openWindow: OpenWindowAction, entry: LogbookEntry) {
        CoachingTarget.shared.show(entry)
        openWindow(id: windowID)
    }

    /// Whose Undo the window has. It can have none yet when it first appears.
    private struct UndoOf: Equatable {
        let source: String?
        let undo: ObjectIdentifier?
    }

    /// What the window reads: a session asked for in the Logbook, else that of the video in front.
    private var source: (any CoachingSource)? {
        if case .logbook = target.kind { return target.logbookSource }
        return active.editor.map { target.source(beside: $0) }
    }

    var body: some View {
        let source = source
        Group {
            if let source {
                CoachingContent(source: source)
                    .id(source.id)
                    // The menu bar reaches the video from here too: its items apply to it.
                    .focusedSceneValue(\.editor, source.editor)
                    .background {
                        // Choices the video keeps are steps of its Undo; a session's are the window's own.
                        if source.ownVideo != nil { DocumentWindowTag() }
                    }
            } else {
                ContentUnavailableView(
                    "No Video Open", systemImage: "flag.checkered",
                    description: Text(
                        "Open a video with a data file, or select a session in the Logbook, and choose Session ▸ "
                            + "Coach… to see where its laps lost time."))
            }
        }
        .onChange(of: UndoOf(source: source?.id, undo: undoManager.map(ObjectIdentifier.init)), initial: true) {
            target.keepUndo(undoManager, of: source?.id)
        }
        .frame(minWidth: 880, minHeight: 480)
        .toolbar {
            // In the window's own toolbar from the start: an item that came with the analysis
            // changed the toolbar under the view that registers the window for Undo (#458).
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $mode) {
                    ForEach(CoachingMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help(
                    "Be taken through the lap's biggest losses, see every corner at once, or lay the laps over "
                        + "each other"
                )
                .disabled(source == nil)
                .accessibilityIdentifier("coaching.mode")
            }
            // Beside the picker, not at the far end: a toolbar button that a flexible space pushes
            // to the trailing edge gets no hover, so no help tag (#733, `.claude/rules/appui.md`).
            ToolbarItem(placement: .principal) {
                // The same laps, raced round the circuit (#415).
                Button("Replay", systemImage: "car.side") {
                    if case .logbook = target.kind, let source = target.logbookSource {
                        ReplayWindow.open(openWindow, entry: source.entry)
                    } else {
                        ReplayWindow.open(openWindow)
                    }
                }
                .help("Race this session's laps round the circuit in 3D")
                .accessibilityIdentifier("coaching.replay")
            }
        }
    }
}

/// What the window reads for the front document: which input, lap and reference, resolved from
/// the project's coaching settings with the defaults filled in.
struct CoachingSelection: Hashable, Sendable {
    var input: Input
    var lapNumber: Int
    var reference: CoachingSettings.Reference
    var alignByPosition: Bool
    /// A cheap fingerprint of the session, so a re-import, or its laps cut elsewhere, re-reads the analysis.
    var sessionStamp: Int
    /// The stretches marked as traffic or a flag (#571); a mark re-reads the analysis.
    var traffic: [TrafficSpan] = []
    /// The stretches whose traffic suggestions were dismissed (#572); a dismissal re-reads it.
    var dismissedTraffic: [LapProfile.Window] = []
    /// The laps that do not count (#554), wherever the source keeps them; a mark re-reads it.
    /// Not part of `settings`: the source keeps them itself.
    var lapMarks: [LapMark] = []
    /// Moves on when a video has been read for traffic (#573), so the lap is read again with it.
    var videoReadings = 0

    var settings: CoachingSettings {
        CoachingSettings(
            dataInputID: input.id, lap: lapNumber, reference: reference, alignByPosition: alignByPosition,
            traffic: traffic, dismissedTraffic: dismissedTraffic)
    }

    /// `session` with the marks chosen here: traffic, dismissed suggestions, laps left out.
    func marking(_ session: TelemetrySession) -> TelemetrySession {
        var marked = session
        marked.traffic = traffic
        marked.dismissedTraffic = dismissedTraffic
        marked.lapMarks = lapMarks
        return marked
    }

    /// The analysis options the choices amount to: the window offers the telemetry's traffic
    /// suggestions (#572).
    var options: CoachingOptions {
        var options = CoachingOptions()
        options.suggestsTraffic = true
        if alignByPosition { options.alignment = .byPosition }
        return options
    }
}

/// A lap of another data file, as a reference.
struct OtherReference: Sendable {
    let session: TelemetrySession
    let label: String
    let lap: Int
}

/// What a walkthrough is the walkthrough of: a lap and its reference, as asked for once (#760).
struct WalkthroughKey: Hashable {
    let selection: CoachingSelection
    let request: Int
}
