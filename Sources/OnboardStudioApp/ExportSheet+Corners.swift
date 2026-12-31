import MediaKit
import ProjectModel
import SwiftUI

extension ExportSheet {
    /// Not yet what would be written: the video is being read with another comparison (#937), or the corners are.
    var isReading: Bool { !editor.comparisonIsRead || (rangeMode == "eachCorner" && cornerFiles == nil) }

    /// Every corner's clip, read off the main thread when the choice changes (#326).
    @ViewBuilder var eachCornerOptions: some View {
        if let file = editor.fileOfCoachingExports {
            VideoComparisonControls(editor: editor, file: file, choosesLap: true)
        }
        Toggle("Only corners that lost time", isOn: $onlyOpportunityCorners)
            .accessibilityIdentifier("export.onlyOpportunityCorners")
            .help("Leave out the corners where no time was lost against the lap compared with")
        CornerRetimeOptions(choice: $cornerRetime)
        Text(cornerSentence)
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityIdentifier("export.cornerFiles")
            .task(
                id: CornerFilesKey(
                    onlyOpportunities: onlyOpportunityCorners, retime: cornerRetime.value,
                    comparison: editor.project.coaching, isRead: editor.comparisonIsRead)
            ) { await readCorners() }
    }

    private var cornerSentence: String {
        guard let cornerFiles else { return editor.comparisonFailed ? "" : "Reading the corners…" }
        guard !cornerFiles.isEmpty else {
            return onlyOpportunityCorners
                ? "No corners to write: this lap lost no time, or it has no position, distance or lap to compare with."
                : "No corners to write; the lap needs position, distance and a lap to compare with."
        }
        return "Writes \(cornerFiles.count) \(cornerFiles.count == 1 ? "file" : "files"): "
            + cornerFiles.map(\.title).joined(separator: ", ")
            + ", each from two seconds before the brake point to two seconds after the corner"
            + cornerRetime.summary + "."
    }

    private func readCorners() async {
        cornerFiles = nil
        // Asked again once what was chosen has been read.
        guard editor.comparisonIsRead else { return }
        guard let loaded = editor.loadedForExport else { return cornerFiles = [] }
        let range = ExportRange.eachCorner(onlyOpportunities: onlyOpportunityCorners, retime: cornerRetime.value)
        let duration = editor.duration
        let files = await Task.detached(priority: .userInitiated) {
            ProjectCompiler.cornerExports(range, in: loaded, duration: duration)
        }.value
        // Another choice made meanwhile lists its own.
        if !Task.isCancelled { cornerFiles = files }
    }
}
