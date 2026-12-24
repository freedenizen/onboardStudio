import ProjectModel
import SwiftUI
import TelemetryKit

/// The line-up controls under the Analysis picture (#929), beside the traces and the map rather
/// than over them: each press applies at once, so it is look, nudge, look again, as the editor's
/// Sync panel has it (#76).
struct ClipLineUpPanel: View {
    let model: LapAnalysisModel
    let control: ClipLineUpControl
    /// Goes to the session's day, where a clip is given to it.
    let showDay: () -> Void
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Line Up Clip").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("lineUp.title")
                Spacer()
                Button("Done") { model.endLineUp() }
                    .help("Put the line-up controls away; the line-up is saved already")
                    .accessibilityIdentifier("lineUp.done")
            }
            if let entry = control.entry, let clip = control.clip {
                if let session = model.lineUpSession {
                    controls(entry, clip, session)
                } else {
                    ProgressView("Reading the session…").controlSize(.small)
                }
            } else {
                noClip
            }
        }
        .controlSize(.small)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .task(id: control.clip?.id) { await control.readFrameRate() }
        .onDisappear { control.stopMatching() }
    }

    @ViewBuilder private var noClip: some View {
        Text(
            "This session has no clip to line up. Give it one under Clips on its day, or add the camera's files there."
        )
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("lineUp.noClip")
        Button("Show the Day", action: showDay)
            .accessibilityIdentifier("lineUp.showDay")
    }

    @ViewBuilder
    private func controls(_ entry: LogbookEntry, _ clip: ClipRecord, _ session: TelemetrySession) -> some View {
        let placement = clip.placement(in: entry, session)
        name(clip)
        VStack(alignment: .leading, spacing: 2) {
            Text(clip.lineUpSummary(in: entry, session))
                .accessibilityIdentifier("lineUp.placement")
            if placement != .ownSession, let start = clip.startSummary(in: session) {
                Text(start).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("lineUp.start")
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        if placement != .ownSession {
            if placement == .notLinedUp {
                Button("Place at Session Start") { control.placeAtStart(of: session, undo: undoManager) }
                    .disabled(control.matching != nil)
                    .help("Start the clip where the session starts, then move it from there")
                    .accessibilityIdentifier("lineUp.placeAtStart")
            } else {
                steps(session)
            }
            automatic(clip, session)
            if clip.lineUp?.origin == .byHand {
                Button("Clear Line-Up") { control.clear(undo: undoManager) }
                    .disabled(control.matching != nil)
                    .help("Take away the line-up set by hand")
                    .accessibilityIdentifier("lineUp.clear")
            }
            if let note = control.noteText {
                Text(note).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lineUp.note")
            }
        }
    }

    @ViewBuilder private func name(_ clip: ClipRecord) -> some View {
        let clips = control.clips
        if clips.count > 1 {
            Picker("Clip", selection: Binding(get: { clip.id }, set: { model.lineUpClip($0) })) {
                ForEach(clips) { Text($0.name).tag($0.id) }
            }
            .help("Which of the session's clips to line up")
            .accessibilityIdentifier("lineUp.clip")
        } else {
            Text(clip.name).lineLimit(1).truncationMode(.middle).help(clip.name)
                .accessibilityIdentifier("lineUp.clip")
        }
    }

    // MARK: - The steps

    private func steps(_ session: TelemetrySession) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
            ForEach(LineUpStep.Direction.allCases, id: \.self) { way in
                GridRow {
                    Text(way.title).foregroundStyle(.secondary).accessibilityHidden(true)
                    ForEach(LineUpStep.allCases, id: \.self) { step in
                        Button(step.title) { control.move(step, way, in: session, undo: undoManager) }
                            .disabled(isOff(step))
                            .help(help(step, way))
                            .accessibilityLabel(step.label(way))
                            .accessibilityIdentifier("lineUp.\(way.rawValue).\(step.rawValue)")
                    }
                }
            }
        }
        .monospacedDigit()
    }

    private func isOff(_ step: LineUpStep) -> Bool {
        control.matching != nil || step.seconds(.later, frameRate: control.frameRate?.framesPerSecond) == nil
    }

    private func help(_ step: LineUpStep, _ way: LineUpStep.Direction) -> String {
        if step == .frame {
            switch control.frameRate {
            case .known: break
            case nil: return "Reading how long a frame of the clip is"
            case .fileMissing: return "The clip's file is not where it was, so how long its frames are is not known"
            case .unknown: return "The clip's file does not say how long its frames are"
            }
        }
        return way == .earlier
            ? "Start the clip earlier in the session: for a picture that is behind the data"
            : "Start the clip later in the session: for a picture that is ahead of the data"
    }

    // MARK: - The match

    @ViewBuilder private func automatic(_ clip: ClipRecord, _ session: TelemetrySession) -> some View {
        if let matching = control.matching {
            progress(matching.progress) {
                Button("Stop") { control.stopMatching() }
                    .help("Stop matching and leave the clip where it is")
                    .accessibilityIdentifier("lineUp.stop")
            }
        } else if case .working(let fraction) = ClipLineUps.shared.states[clip.id]?.state {
            // Asked for by the Logbook itself, for a clip its clock does not place (#751).
            progress(fraction) { EmptyView() }
        } else {
            Button("Match Sound and Movement") { control.match(in: session, undo: undoManager) }
                .disabled(control.frameRate == .fileMissing)
                .help(
                    control.frameRate == .fileMissing
                        ? "The clip's file is not where it was"
                        : "Line the clip up by its sound, or the movement in its picture, and the car's speed"
                )
                .accessibilityIdentifier("lineUp.match")
        }
    }

    private func progress(_ fraction: Double?, @ViewBuilder stop: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Matching the clip's sound and movement…").font(.callout).foregroundStyle(.secondary)
                .accessibilityIdentifier("lineUp.matching")
            HStack {
                ProgressView(value: fraction).progressViewStyle(.linear)
                    .accessibilityLabel("Matching the Clip")
                stop()
            }
        }
    }
}
