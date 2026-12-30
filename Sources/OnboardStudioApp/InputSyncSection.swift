import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Where a clip or a data file sits in the video. A clip that follows the Logbook (#930) keeps its place on
/// the timeline, its head and its speed here, which move its session with it; its data has none of its own.
struct InputSyncSection: View {
    @Bindable var editor: EditorModel
    let input: Input

    var body: some View {
        Section("Synchronization") {
            LogbookLineUpRows(editor: editor, input: input)
            if input.kind.isData { LoggerFollowingRows(editor: editor, input: input) }
            if !editor.project.takesSyncFromLogbook(input.id) {
                fields
                if input.kind.isVideo { clipRows } else { dataRows }
            }
        }
    }

    /// The clips that move with this one, itself among them.
    private var stays: Set<InputID> { editor.inputsMoving(with: input.id) }

    @ViewBuilder private var videoStartButtons: some View {
        Button("Start After Previous Clip") { editor.chainAfterPreviousVideo(input.id) }
            .fixedSize()
            .disabled(editor.previousVideo(before: input.id).map { stays.contains($0.id) } ?? true)
            .help(
                editor.previousVideo(before: input.id).map { stays.contains($0.id) } == true
                    ? "Both clips follow the Logbook, which says how far apart they are"
                    : "Begin where the clip before this one ends")
        Button("Start at 0") { editor.setOffset(of: input.id, to: 0, name: "Move Clip to Start") }
            .fixedSize()
            .disabled(input.sync.offsetInProject == editor.leastOffset(of: input.id))
    }

    @ViewBuilder private var fields: some View {
        // Seconds are not grouped in threes: a clock-time position read "1,773,483,132.2" (#457).
        NumberField(
            "Start position in file (s)",
            value: binding(\.sync.startPositionInInput, name: "Change Start Position"), grouped: false
        )
        .accessibilityIdentifier("sync.startPosition")
        if let note = editor.sessions[input.id]?.clockPositionNote(input.sync.startPositionInInput) {
            Text(note).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("sync.startPosition.clock")
        }
        NumberField(
            "Offset in video (s)", value: binding(\.sync.offsetInProject, name: "Change Offset"), grouped: false
        )
        .accessibilityIdentifier("sync.offset")
        NumberField("Play speed", value: binding(\.sync.playSpeed, name: "Change Speed"))
            .accessibilityIdentifier("sync.speed")
    }

    @ViewBuilder private var clipRows: some View {
        // Whole at the inspector's narrowest, one above the other there (#759): side by
        // side, the first was cut to "Start After Previo…".
        ViewThatFits(in: .horizontal) {
            HStack { videoStartButtons }
            VStack(alignment: .leading) { videoStartButtons }
        }
        if let end = editor.end(of: input) {
            Text("Plays from \(fmt(input.sync.offsetInProject)) s to \(fmt(end)) s of the video.")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Text("Order").foregroundStyle(.secondary)
            Spacer()
            Button {
                editor.moveInput(input.id, by: -1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .help("Move up the list").accessibilityLabel("Move Up")
            .disabled(editor.project.inputs.first?.id == input.id)
            Button {
                editor.moveInput(input.id, by: 1)
            } label: {
                Image(systemName: "arrow.down")
            }
            .help("Move down the list").accessibilityLabel("Move Down")
            .disabled(editor.project.inputs.last?.id == input.id)
        }
        Text(
            stays.count > 1
                ? "Drag a clip in the timeline to move it; the rest of its session goes with it."
                : "Drag the clips in the timeline to move them; they snap to each other's ends."
        )
        .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var dataRows: some View {
        if input.kind.isData { DataAlignmentRow(editor: editor, input: input) }
        Button("Synchronize with Clip…") { editor.showSyncWizard = true }
        if let suggestion = editor.suggestedSync(for: input.id) {
            Button("Auto-Sync from Timestamps") { editor.autoSync(input.id) }
            Text("Aligns the data's clock with the clip's \(suggestion.videoClock).").font(.caption)
                .foregroundStyle(.secondary)
        } else if let explanation = editor.clockGapExplanation(for: input.id) {
            Text(explanation + " Sync by motion or by hand instead.").font(.caption)
                .foregroundStyle(.secondary)
        }
        if input.kind.isData, !editor.project.videoInputs.isEmpty {
            if let progress = editor.motionSyncProgress {
                HStack {
                    if progress > 0 {
                        ProgressView(value: progress) { Text("Analysing picture motion…") }
                    } else {
                        ProgressView { Text("Listening to the audio…") }
                    }
                    Button("Cancel") { editor.cancelMotionSync() }
                }
            } else {
                Button("Auto-Sync by Motion") { editor.motionSync(input.id) }
                    .disabled(editor.motionSyncTask != nil)
                Text("Matches the clip's sound and motion against the log's speed; needs no clocks.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Input, T>, name: String) -> Binding<T> {
        Binding(
            get: { editor.project.input(input.id)?[keyPath: keyPath] ?? input[keyPath: keyPath] },
            set: { value in editor.updateInput(input.id, name: name) { $0[keyPath: keyPath] = value } })
    }

    private func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.2f", value)
    }
}
