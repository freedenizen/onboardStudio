import MediaKit
import ProjectModel
import SwiftUI

extension ExportSheet {
    /// Not yet what would be written: the video is being read with another comparison (#937), or the corners are.
    var isReading: Bool { !editor.comparisonIsRead || (rangeMode == "eachCorner" && corners == nil) }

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
        guard let corners else { return editor.comparisonFailed ? "" : "Reading the corners…" }
        return Self.words(for: corners, onlyOpportunities: onlyOpportunityCorners, retime: cornerRetime.summary)
    }

    /// What the export writes, or why it writes nothing.
    static func words(for corners: CornerExportList, onlyOpportunities: Bool, retime: String) -> String {
        let files = corners.files
        guard files.isEmpty else {
            return "Writes \(files.count) \(files.count == 1 ? "file" : "files"): "
                + files.map(\.title).joined(separator: ", ")
                + ", each from two seconds before the brake point to two seconds after the corner" + retime + "."
        }
        if corners.outside > 0 {
            return onlyOpportunities
                ? "No corners to write: the ones where this lap lost time are outside this video."
                : "No corners to write: this lap’s are outside this video."
        }
        return onlyOpportunities
            ? "No corners to write: this lap lost no time, or it has no position, distance or lap to compare with."
            : "No corners to write; the lap needs position, distance and a lap to compare with."
    }

    private func readCorners() async {
        corners = nil
        let read = await Self.corners(
            .eachCorner(onlyOpportunities: onlyOpportunityCorners, retime: cornerRetime.value), of: editor)
        // Another choice made meanwhile lists its own.
        if !Task.isCancelled { corners = read }
    }

    /// `nil` while the video is read with what was chosen: to be asked again once it has been.
    static func corners(_ range: ExportRange, of editor: EditorModel) async -> CornerExportList? {
        guard editor.comparisonIsRead else { return nil }
        guard let loaded = editor.loadedForExport else { return CornerExportList() }
        let duration = editor.duration
        return await Task.detached(priority: .userInitiated) {
            ProjectCompiler.cornerExportList(range, in: loaded, duration: duration)
        }.value
    }
}
