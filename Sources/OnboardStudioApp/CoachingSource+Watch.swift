import AVFoundation
import MediaKit
import ProjectModel
import TelemetryKit

/// One stretch Watch plays (#516): a player item, the part of it that shows a piece of the corner,
/// and what that piece is.
struct WatchClip {
    let title: String
    let item: AVPlayerItem
    let range: ClosedRange<Double>
}

extension CoachingSelection {
    /// The reference was driven as one stretch of this lap's own session.
    var referenceIsThisSession: Bool {
        switch reference {
        case .sessionBest, .lap, .fastestRolling: true
        case .compositeOptimal, .otherInput, .logbook: false
        }
    }
}

extension CoachingAnalysis {
    /// "Lap 2", "Lap 4, your best lap".
    func watchTitle(_ side: CornerFootage.Side, lapNumber: Int) -> String {
        side == .lap ? "Lap \(lapNumber)" : "\(reference.label), \(referencePhrase)"
    }
}

/// A project plays the corner in its own picture, overlays and all: the preview's composition,
/// from where the data's sync and any retimes put it.
extension CoachingSource {
    func clipsInVideo(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) -> [WatchClip] {
        guard let editor, let shown = inputInVideo, let compiled = editor.preview.compiled,
            editor.camera(for: shown.id) != nil
        else { return [] }
        let referenceInput: Input? =
            switch selection.reference {
            case .sessionBest, .lap, .fastestRolling: shown
            case .otherInput(let id, _): editor.camera(for: id) != nil ? editor.project.input(id) : nil
            case .compositeOptimal, .logbook: nil
            }
        let item = AVPlayerItem(asset: compiled.composition)
        item.videoComposition = compiled.videoComposition
        item.audioMix = compiled.audioMix
        let pieces = CornerFootage.pieces(of: comparison, in: analysis, referenceIsFootage: referenceInput != nil)
        return pieces.compactMap { piece in
            guard let input = piece.side == .lap ? shown : referenceInput,
                let range = CornerFootage.outputRange(
                    of: piece.sessionTimes, sync: input.sync, timeMap: compiled.timeMap)
            else { return nil }
            return WatchClip(
                title: analysis.watchTitle(piece.side, lapNumber: selection.lapNumber), item: item, range: range)
        }
    }
}

extension ProjectCoachingSource {
    func watchClips(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) async -> [WatchClip] {
        clipsInVideo(for: comparison, analysis: analysis, selection: selection)
    }
}

/// A logbook session with no video open on it plays the corner from the day's own clips, lined up by the camera's clock
/// and the logger's, or — for a clip given to the session by hand — by its sound and movement
/// (#751), as a project made from the session would line them up.
extension LogbookCoachingSource {
    func watchClips(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) async -> [WatchClip] {
        let shown = clipsInVideo(for: comparison, analysis: analysis, selection: selection)
        guard shown.isEmpty, let session else { return shown }
        let placed = LogbookModel.shared.placedClips(of: entry, session: session)
        let records = placed.map(\.clip)
        let recordings = placed.map { CornerFootage.Recording(start: $0.start, duration: $0.clip.durationSeconds ?? 0) }
        guard !recordings.isEmpty else { return [] }
        let pieces = CornerFootage.pieces(
            of: comparison, in: analysis, referenceIsFootage: selection.referenceIsThisSession)
        var items: [Int: AVPlayerItem] = [:]
        var clips: [WatchClip] = []
        for piece in pieces {
            guard
                let found = CornerFootage.recordingRange(of: piece.sessionTimes, recordings: recordings)
            else { continue }
            if items[found.recording] == nil {
                guard let asset = try? await RecordingAsset.open(records[found.recording]) else { continue }
                items[found.recording] = AVPlayerItem(asset: asset)
            }
            guard let item = items[found.recording] else { continue }
            clips.append(
                WatchClip(
                    title: analysis.watchTitle(piece.side, lapNumber: selection.lapNumber), item: item,
                    range: found.range))
        }
        return clips
    }
}
