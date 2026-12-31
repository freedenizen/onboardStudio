import MediaKit
import ProjectModel
import SwiftUI

/// Keeps a video in step with the Logbook while its window is open (#930), and asks which line-up to keep.
/// A view of its own, so that a change of the Logbook draws nothing of the editor again.
struct LogbookFollower: View {
    @Bindable var editor: EditorModel
    private var logbook = LogbookModel.shared
    private var lineUps = ClipLineUps.shared

    init(editor: EditorModel) { self.editor = editor }

    /// What a line-up is made of, for every clip the Logbook has, and the line-ups that have ended.
    private struct Key: Equatable {
        let clips: [[ClipRecord]]
        let finished: [UUID: Int]
    }

    var body: some View {
        Color.clear
            .onChange(of: Key(clips: logbook.days.map(\.clips), finished: lineUps.finished)) { editor.logbookChanged() }
            .onChange(of: editor.loggersDue) { editor.logbookChanged() }
            .onChange(of: editor.mappingsDue) { editor.logbookMappingsChanged() }
            .onChange(of: editor.lapsDue) { editor.logbookLapsChanged() }
            .onChange(of: editor.trafficDue) { editor.logbookTrafficChanged() }
            .onChange(of: logbook.circuitRetimer.activity) { editor.sayCircuitChange() }
            .alert(
                "Follow the Logbook's line-up?",
                isPresented: Binding(
                    get: { editor.following.offer != nil }, set: { if !$0 { editor.following.offer = nil } }),
                presenting: editor.following.offer
            ) { offer in
                if offer.canKeep {
                    Button("Keep This Video's Line-Up") { editor.keepOwnLineUp(offer) }
                        .keyboardShortcut(.defaultAction)
                }
                if offer.canTake { Button("Use the Logbook's") { editor.takeLogbookLineUp(offer) } }
                // Return never changes the video: it keeps its line-up, or nothing happens.
                Button("Cancel", role: .cancel) {}
                    .keyboardShortcut(offer.canKeep ? .cancelAction : .defaultAction)
            } message: { offer in
                Text(offer.words)
            }
            .background(Color.clear.asksWhichMapping(of: editor, inWindow: false))
            .background(Color.clear.asksWhoseLaps(of: editor))
            .background(Color.clear.asksAboutTheCircuit(of: editor))
    }
}

/// **Line Up in Logbook…**: the session's Analysis, with the clip chosen, where its line-up is seen and set.
struct LineUpInLogbookButton: View {
    static let title = "Line Up in Logbook…"
    let editor: EditorModel
    var identifier = "sync.lineUpInLogbook"
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(Self.title) { Self.open(editor, openWindow) }
            .help("See the clip beside its session's data in the Logbook, and move it into place there")
            .accessibilityIdentifier(identifier)
    }

    static func open(_ editor: EditorModel, _ openWindow: OpenWindowAction) {
        guard let target = editor.lineUpTarget else { return }
        LogbookModel.shared.lineUpRequest = ClipLineUpRequest(entry: target.session, clip: target.clip)
        openWindow(id: LogbookWindow.windowID)
    }

    /// The Sync button, ⌘Y and their like: the Logbook for a video that follows it, else the panel.
    static func synchronize(_ editor: EditorModel, _ openWindow: OpenWindowAction) {
        if editor.isLinedUpInLogbook { open(editor, openWindow) } else { editor.showSyncWizard = true }
    }
}

/// What a clip's or data file's Synchronization says of the Logbook: how it is lined up there, the way to it
/// and out of it, or the offer to follow.
struct LogbookLineUpRows: View {
    let editor: EditorModel
    let input: Input

    var body: some View {
        if let session = followedSession {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(clips(of: session)) { clip in
                    Text(words(clip, session)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sync.followsLogbook")
            LineUpInLogbookButton(editor: editor)
            Button("Stop Following the Logbook") { editor.stopFollowingLogbook(session) }
                .help("Keep the line-up as it is, and line this video's clips and data up here from now on")
                .accessibilityIdentifier("sync.stopFollowing")
            if input.kind.isVideo {
                Text("The other clips of its session and their data move with it on the timeline.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if let session = editor.followOfferSession(for: input.id) {
            Button("Follow the Logbook's Line-Up…") { editor.offerToFollow(session) }
                .accessibilityIdentifier("sync.followLogbook")
            Text("The Logbook has \(input.kind.isVideo ? "this clip" : "a clip here") with its session.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var followedSession: UUID? {
        if let link = input.logbookClip { return link.sessionID }
        return editor.project.takesSyncFromLogbook(input.id) ? input.dataSettings?.logbookEntryID : nil
    }

    /// The clip itself, or for the data each clip it is lined up with, once however often it was split.
    private func clips(of session: UUID) -> [Input] {
        if input.kind.isVideo { return [input] }
        var seen: Set<UUID> = []
        return editor.project.clips(following: session).filter {
            $0.logbookClip.map { seen.insert($0.clipID).inserted } ?? false
        }
    }

    private func words(_ clip: Input, _ session: UUID) -> String {
        let standing = clip.logbookClip.flatMap { editor.following.sessions[session]?.standings[$0.clipID] }
        return FollowingStanding.words(standing, clip: clip.label)
    }
}
