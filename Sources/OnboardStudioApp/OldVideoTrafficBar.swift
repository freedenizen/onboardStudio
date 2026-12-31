import ProjectModel
import SwiftUI

/// Asked once of a video that an earlier version saved (#937), when a corner marked in it or on its session is not marked
/// on the other: whether the video is to have the session's marks, or the session the video's. Until it is answered, and
/// when it is closed, the video is as it was saved.
struct OldVideoTrafficBar: View {
    let editor: EditorModel
    let question: TrafficQuestion

    private var title: String { TrafficWording.title(question) }
    private var words: String { TrafficWording.words(question, file: editor.trafficFile(question)) }

    var body: some View {
        PromptBar(
            symbol: "questionmark.circle.fill", title: title, detail: words,
            identifier: "trafficQuestion",
            close: .init(
                name: TrafficWording.keep, help: TrafficWording.keepHelp, identifier: "trafficQuestion.keep",
                action: { editor.keepOwnTraffic(question) }),
            wordsWidth: 560, detailLines: 7
        ) {
            TrafficChangeOver(
                editor: editor, question: question, offersUse: question.differs && !question.sessions.isEmpty,
                identifier: "trafficQuestion"
            )
        }
        .onAppear { AccessibilityNotification.Announcement("\(title). \(words)").post() }
    }
}

/// The two ways for a video with traffic marks of its own to follow its session.
struct TrafficChangeOver: View {
    let editor: EditorModel
    let question: TrafficQuestion
    var offersUse = true
    let identifier: String
    /// Told once the video has changed.
    var changed: () -> Void = {}
    /// Reading the session's file for the laps left out takes a moment.
    @State private var isSaving = false

    var body: some View {
        if offersUse {
            Button("Use the Session’s") {
                editor.useSessionTraffic(question)
                changed()
            }
            .help(TrafficWording.useHelp)
            .disabled(isSaving)
            .accessibilityIdentifier("\(identifier).use")
        }
        if question.canSave {
            Button("Save to the Session") {
                isSaving = true
                Task {
                    if await editor.saveTrafficToSession(question) { changed() }
                    isSaving = false
                }
            }
            .help(TrafficWording.saveHelp)
            .disabled(isSaving)
            .accessibilityIdentifier("\(identifier).save")
        }
    }
}

/// Said where corners are marked, or drawn: the video has marks of its own, with the way to follow its session.
struct OwnTrafficNote: View {
    let editor: EditorModel
    let file: InputID
    let words: (TrafficQuestion) -> String
    let identifier: String
    var changed: () -> Void = {}

    var body: some View {
        if let question = editor.ownTraffic(of: file) {
            VStack(alignment: .leading, spacing: 6) {
                Text(words(question))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(identifier)
                HStack {
                    TrafficChangeOver(editor: editor, question: question, identifier: identifier, changed: changed)
                }
                .controlSize(.small)
            }
        }
    }
}

extension CoachingSource {
    /// The note beside a mark, for the video open on the session. It is the video that changes: its window comes
    /// forward, where that is seen and taken back.
    @ViewBuilder var ownTrafficNote: some View {
        if let editor, let input = inputInVideo, ownVideo == nil {
            OwnTrafficNote(
                editor: editor, file: input.id, words: { _ in TrafficWording.inCoaching },
                identifier: "coaching.ownTraffic",
                changed: { ActiveEditor.shared.window(of: editor)?.makeKeyAndOrderFront(nil) })
        }
    }
}
