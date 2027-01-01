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

/// What Watch has of a corner: what it plays, or why the clip that covers the corner shows nothing (#1016).
struct WatchFootage {
    var clips: [WatchClip] = []
    var problem: MissingPicture?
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
    ) async -> WatchFootage {
        WatchFootage(clips: clipsInVideo(for: comparison, analysis: analysis, selection: selection))
    }
}

/// A logbook session with no video open on it plays the corner from the day's own clips, lined up by the camera's clock
/// and the logger's, or — for a clip given to the session by hand — by its sound and movement
/// (#751), as a project made from the session would line them up.
extension LogbookCoachingSource {
    func watchClips(
        for comparison: CornerComparison, analysis: CoachingAnalysis, selection: CoachingSelection
    ) async -> WatchFootage {
        var found = WatchFootage(clips: clipsInVideo(for: comparison, analysis: analysis, selection: selection))
        guard found.clips.isEmpty, let session else { return found }
        let placed = LogbookModel.shared.placedClips(of: entry, session: session)
        let records = placed.map(\.clip)
        let recordings = placed.map { CornerFootage.Recording(start: $0.start, duration: $0.clip.durationSeconds ?? 0) }
        guard !recordings.isEmpty else { return found }
        let pieces = CornerFootage.pieces(
            of: comparison, in: analysis, referenceIsFootage: selection.referenceIsThisSession)
        var items: [Int: (item: AVPlayerItem, opened: RecordingAsset.Opened)] = [:]
        for piece in pieces {
            guard let place = CornerFootage.recordingRange(of: piece.sessionTimes, recordings: recordings) else {
                continue
            }
            do {
                let known = items[place.recording]
                let opened =
                    if let known { known.opened } else { try await RecordingAsset.open(records[place.recording]) }
                let item = known?.item ?? AVPlayerItem(asset: opened.asset)
                items[place.recording] = (item, opened)
                let range = try opened.pictured(of: place.range)
                found.clips.append(
                    WatchClip(
                        title: analysis.watchTitle(piece.side, lapNumber: selection.lapNumber), item: item, range: range
                    ))
                // Cut short where a file is missing, and it says so (#1086).
                if range != place.range, let missing = opened.missing {
                    found.problem = found.problem ?? .filesNotFound(missing.names)
                }
            } catch {
                found.problem = found.problem ?? error.missingPicture
            }
        }
        return found
    }
}
