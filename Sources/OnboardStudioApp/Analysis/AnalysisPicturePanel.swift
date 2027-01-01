import AVKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The picture of one chosen lap at the cursor (#556), the project's own or the day's clip; Play
/// runs it from there with the cursor following round every trace.
struct AnalysisPicturePanel: View {
    @Bindable var model: LapAnalysisModel
    let analysis: LapAnalysis
    let colors: [Color]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoPlayer(player: model.picture.player)
                // On the player alone: put on after the words over it, they were read in place of the words.
                .accessibilityLabel("Picture of \(label)")
                .accessibilityIdentifier("analysis.picture")
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    // Not the last frame it did show, which would be taken for this place's (#929).
                    if let missing = model.filesMissingAtCursor {
                        inPlaceOfThePicture("The clip's \(MissingPicture.couldNotBeFound(missing)).")
                            .accessibilityIdentifier("analysis.picture.missingFile")
                    } else if isElsewhere {
                        inPlaceOfThePicture("The clip does not show this place.")
                            .accessibilityIdentifier("lineUp.outside")
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 8) {
                Button(model.picture.isPlaying ? "Pause" : "Play") {
                    if model.picture.isPlaying { model.pausePicture() } else { model.playPicture() }
                }
                .disabled((isElsewhere || model.filesMissingAtCursor != nil) && !model.picture.isPlaying)
                .help("Play this lap's picture from the cursor, the cursor following it")
                .accessibilityIdentifier("analysis.picture.play")
                if model.footage.count > 1 {
                    // A closure, not `model.showPicture(of:)` itself: handed over as a method, the
                    // setter needed a thunk that crashed the compiler in CodeQL's build (#639).
                    Picker(
                        "Picture of",
                        selection: Binding(get: { model.picture.trace }, set: { model.showPicture(of: $0) })
                    ) {
                        ForEach(analysis.traces.filter { model.footage[$0.id] != nil }) { trace in
                            Text(trace.label).tag(trace.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Whose picture to show")
                    .accessibilityIdentifier("analysis.picture.lap")
                } else {
                    Circle().fill(colors[model.picture.trace % colors.count]).frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(label).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            // A lap left out of the picture says why, rather than the picker leaving it out
            // without a word (#895).
            MissingPicturesNote(lines: model.missingPictures(in: analysis))
        }
        .onAppear(perform: model.showPicture)
        .onDisappear { model.picture.stop() }
    }

    private func inPlaceOfThePicture(_ words: String) -> some View {
        Text(words)
            .font(.callout).padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial)
    }

    /// Lining a clip up, the cursor is at a place the picture up does not have.
    private var isElsewhere: Bool { model.lineUp != nil && !model.pictureShowsCursor }

    private var label: String {
        analysis.traces.first { $0.id == model.picture.trace }?.label ?? ""
    }
}

/// Why each chosen lap of a Logbook session has no picture, a line each (#895): under the picture,
/// or where it would be when no chosen lap has one.
struct MissingPicturesNote: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(lines, id: \.self) { line in
                Text(line).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("analysis.picture.missing")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
