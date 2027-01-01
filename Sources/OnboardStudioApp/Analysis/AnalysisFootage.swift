import AVFoundation
import MediaKit
import ProjectModel
import TelemetryKit

/// Where a lap's picture is (#556): a player item, and the item's time for a time of the lap's session.
struct AnalysisFootage {
    let item: AVPlayerItem
    /// Seconds into `item` for a session time; `nil` outside the picture.
    let time: (Double) -> Double?
    /// What is played and where it is, to know a clip moved from one that was not (#929).
    var source = Source()

    struct Source: Equatable {
        /// The Logbook's clip; `nil` for a video's own picture.
        var clip: UUID?
        /// Its place on the session's clock.
        var start = 0.0
        /// The later files of its recording that cannot be found (#1086).
        var missing: MissingFiles?
    }

    /// The missing files that `time` of the session is in, by name; `nil` where there is none.
    func missingFiles(at time: Double) -> [String]? {
        source.missing.flatMap { $0.contains(time - source.start) ? $0.names : nil }
    }
}

/// The chosen laps' pictures, by trace, and why a clip that covers a lap shows none (#1016).
struct LapFootage {
    var shown: [Int: AnalysisFootage] = [:]
    var problems: [Int: MissingPicture] = [:]
}

extension LapAnalysisModel {
    /// The picture of every chosen lap that has one: in a project, its own composition, overlays
    /// and all, from where the data's sync and any retimes put it; for a logbook session, the day's
    /// clip that the session's clock puts the lap in, as Coaching's Watch finds it. While a clip is
    /// being lined up its session's laps show that clip and no other (#929). `known` is what the
    /// laps have already: a clip only moved keeps its player item, so a nudge does not open it again.
    func loadFootage(for picks: [ReplayPick], reusing known: [Int: AnalysisFootage] = [:]) async -> LapFootage {
        var found = LapFootage()
        var projectItem: AVPlayerItem?
        for (index, pick) in picks.enumerated() {
            guard let session = pick.session, let lap = session.laps.first(where: { $0.number == pick.number }) else {
                continue
            }
            let group = groups.first { $0.id == pick.groupID }
            if let entry = group?.entry {
                let only = lineUp?.entryID == entry.id ? lineUp : nil
                do {
                    found.shown[index] = try await Self.clipFootage(
                        of: entry, session: session, lap: lap, only: only, known: known[index])
                } catch {
                    found.problems[index] = error.missingPicture
                }
            } else if let editor, let compiled = editor.preview.compiled,
                let input = editor.project.dataInputs.first(where: { $0.id.rawValue.uuidString == pick.groupID }),
                editor.camera(for: input.id) != nil
            {
                let item =
                    projectItem
                    ?? {
                        let item = AVPlayerItem(asset: compiled.composition)
                        item.videoComposition = compiled.videoComposition
                        item.audioMix = compiled.audioMix
                        return item
                    }()
                projectItem = item
                let sync = input.sync
                let timeMap = compiled.timeMap
                found.shown[index] = AnalysisFootage(item: item) { t in
                    CornerFootage.outputRange(of: t...t, sync: sync, timeMap: timeMap)?.lowerBound
                }
            }
        }
        return found
    }

    /// The day's clip a logbook lap was filmed in, where its session's clock puts it — by the
    /// camera's clock and the logger's, or by its sound and movement for a clip given by hand (#751).
    /// `nil` when no clip covers the lap; throws when the one that does cannot be opened (#1016).
    private static func clipFootage(
        of entry: LogbookEntry, session: TelemetrySession, lap: Lap, only: ClipLineUpControl?, known: AnalysisFootage?
    ) async throws(RecordingAsset.OpeningProblem) -> AnalysisFootage? {
        let placed = LogbookModel.shared.placedClips(of: entry, session: session)
            .filter { only == nil || $0.clip.id == only?.clip?.id }
        let records = placed.map(\.clip)
        let recordings = placed.map {
            CornerFootage.Recording(start: $0.start, duration: $0.clip.durationSeconds ?? only?.fileLength ?? 0)
        }
        guard let end = lap.end,
            let found = CornerFootage.recordingRange(of: lap.start...end, recordings: recordings)
        else { return nil }
        let record = records[found.recording]
        let recording = recordings[found.recording]
        func footage(_ item: AVPlayerItem, missing: MissingFiles? = nil) -> AnalysisFootage {
            AnalysisFootage(
                item: item,
                time: { t in
                    let seconds = t - recording.start
                    guard (0...recording.duration).contains(seconds), !(missing?.contains(seconds) ?? false) else {
                        return nil
                    }
                    return seconds
                }, source: AnalysisFootage.Source(clip: record.id, start: recording.start, missing: missing))
        }
        // One with a file missing is opened again: the file may be back.
        if let known, known.source.clip == record.id, known.source.missing == nil { return footage(known.item) }
        let opened = try await RecordingAsset.open(record)
        _ = try opened.pictured(of: found.range)
        return footage(AVPlayerItem(asset: opened.asset), missing: opened.missing)
    }
}

/// The picture panel's player (#556): it shows one lap's frame at the cursor, and plays from there
/// with the cursor following.
@MainActor @Observable final class AnalysisPicture {
    let player = AVPlayer()
    /// The trace whose picture is shown.
    var trace = 0
    private(set) var isPlaying = false
    private var clock: Task<Void, Never>?

    /// The frame of `trace`'s lap at the cursor, when not playing. `exactly` shows that very frame,
    /// which lining a clip up a frame at a time needs (#929); otherwise one near enough, sooner.
    func show(_ footage: AnalysisFootage, at sessionTime: Double, exactly: Bool = false) {
        guard !isPlaying, let seconds = footage.time(sessionTime) else { return }
        if player.currentItem !== footage.item { player.replaceCurrentItem(with: footage.item) }
        let tolerance = exactly ? .zero : CMTime(seconds: 0.05, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance
        )
    }

    /// Plays from the cursor; `advance` is told each session time that passes, until it says stop.
    func play(_ footage: AnalysisFootage, from sessionTime: Double, advance: @escaping (Double) -> Bool) {
        stop()
        show(footage, at: sessionTime)
        isPlaying = true
        player.play()
        let started = Date()
        clock = Task { @MainActor [weak self] in
            while let self, self.isPlaying, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                if !advance(sessionTime + Date().timeIntervalSince(started)) { self.stop() }
            }
        }
    }

    /// Plays by the player's own clock, so the cursor is where the picture is however long the
    /// player took to begin, as lining a clip up needs (#929). It does not begin where the clip
    /// shows nothing, and it ends when the clip does, before the lap or not.
    func playExactly(_ footage: AnalysisFootage, from sessionTime: Double, advance: @escaping (Double) -> Bool) {
        stop()
        guard let first = footage.time(sessionTime) else { return }
        if player.currentItem !== footage.item { player.replaceCurrentItem(with: footage.item) }
        isPlaying = true
        clock = Task { @MainActor [weak self] in
            // Until the seek has landed the player's clock is where it last was: the clip's end, say.
            _ = await self?.player.seek(
                to: CMTime(seconds: first, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            self?.player.play()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard let self, self.isPlaying, !Task.isCancelled else { return }
                let passed = max(0, self.player.currentTime().seconds - first)
                if self.player.hasComeToRest || !advance(sessionTime + passed) { self.stop() }
            }
        }
    }

    func stop() {
        isPlaying = false
        clock?.cancel()
        clock = nil
        player.pause()
    }
}
