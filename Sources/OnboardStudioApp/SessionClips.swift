import MediaKit
import ProjectModel
import SwiftUI

/// A session's clips in its detail: what the camera recorded, how each was lined up with the
/// session's data, and Line Up… to see and correct it (#929).
struct SessionClips: View {
    let entry: LogbookEntry
    let clips: [ClipRecord]
    let lineUp: (ClipRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Clips").font(.subheadline.weight(.semibold))
            ForEach(clips) { clip in row(clip, placement: clip.placement(in: entry)) }
        }
    }

    private func row(_ clip: ClipRecord, placement: ClipRecord.Placement) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "video").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(clip.name)
                Text(ClipMatcher.describe(clip)).foregroundStyle(.secondary)
                Text(placement.sentence).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("logbook.clip.\(clip.name)")
            Spacer(minLength: 8)
            Button("Line Up…") { lineUp(clip) }
                .controlSize(.small)
                .disabled(placement == .ownSession)
                .help(
                    placement == .ownSession
                        ? "The session was read from this clip, so the two are lined up already"
                        : "See this clip against the session's laps, and move it until they agree"
                )
                .accessibilityLabel("Line Up \(clip.name)")
                .accessibilityIdentifier("logbook.clip.\(clip.name).lineUp")
        }
        .font(.callout)
    }
}
