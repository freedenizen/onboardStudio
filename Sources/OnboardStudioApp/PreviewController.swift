import AVFoundation
import Foundation
import MediaKit
import Observation
import ProjectModel

/// Owns the `AVPlayer` that previews the compiled composition. The player plays exactly what the
/// exporter encodes: same composition, same custom compositor.
///
/// The player runs in output time; everything this class says and is told is project time, the
/// timeline's, which retimes slow, speed or hold (#442). It translates at its edge.
@Observable
final class PreviewController {
    let player = AVPlayer()
    private(set) var compiled: CompiledComposition?
    private(set) var isPlaying = false
    /// Project seconds.
    private(set) var currentTime: Double = 0
    /// Project seconds.
    private(set) var duration: Double = 0
    /// Where the player is, output seconds: a held moment has many.
    private var outputTime: Double = 0
    private var timeMap: TimeMap { compiled?.timeMap ?? .identity(duration) }
    private var timeObserver: Any?
    private var isSeeking = false
    /// Told of every move of the playhead. The editor uses it to follow what changes at segment
    /// boundaries without making every view that shows objects depend on `currentTime` (#279).
    @ObservationIgnored var onTimeChange: ((Double) -> Void)?
    /// Where the next composition installed opens, rather than where the playhead is: a reopened
    /// project's place (#820). Taken once.
    @ObservationIgnored var pendingSeek: Double?
    /// The editor remembering where the stopped playhead rests, half a second after it last moved
    /// (#820): a drag along the ruler moves it sixty times a second.
    @ObservationIgnored var remembering: Task<Void, Never>?

    init() {
        player.actionAtItemEnd = .pause
        // The periodic observer stops with the player, so it never sees the player stop itself at
        // the end; without this the transport went on saying Pause.
        NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let ended = (note.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, let item = self.player.currentItem, ended == ObjectIdentifier(item) else { return }
                self.setPlaying(false)
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) {
            [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isSeeking else { return }
                self.outputTime = time.seconds
                self.setTime(self.timeMap.projectTime(atOutput: time.seconds))
                self.setPlaying(self.player.rate != 0)
            }
        }
    }

    /// Installs a freshly compiled composition (inputs changed), keeping the playhead.
    func replace(with compiled: CompiledComposition) {
        let wasPlaying = isPlaying
        let time = pendingSeek ?? currentTime
        pendingSeek = nil
        self.compiled = compiled
        duration = compiled.duration
        let item = AVPlayerItem(asset: compiled.composition)
        item.videoComposition = compiled.videoComposition
        item.audioMix = compiled.audioMix
        player.replaceCurrentItem(with: item)
        seek(to: min(time, compiled.duration))
        if wasPlaying { player.play() }
    }

    /// Swaps only the overlay plan (object edits) and forces the current frame to redraw.
    func update(with compiled: CompiledComposition) {
        self.compiled = compiled
        guard let item = player.currentItem else { return }
        item.videoComposition = compiled.videoComposition
        if player.rate == 0 {
            // Re-seeking to the same time makes AVPlayer re-render the paused frame.
            let time = player.currentTime()
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func togglePlayback() {
        if player.rate != 0 {
            player.pause()
        } else {
            if duration > 0, currentTime >= duration - 0.02 { seek(to: 0) }
            player.play()
        }
        setPlaying(player.rate != 0)
    }

    /// J-K-L (#230): `direction` 1 plays forward, −1 backward, 0 stops. Another tap in the same
    /// direction doubles the speed, up to 8×, as it does in every editor. Returns false when
    /// the picture cannot play backward, so the caller can step instead.
    @discardableResult
    func shuttle(_ direction: Int) -> Bool {
        guard direction != 0 else {
            player.pause()
            setPlaying(false)
            return true
        }
        if direction < 0, player.currentItem?.canPlayReverse != true { return false }
        let current = player.rate
        let speed: Float =
            (current != 0 && (current > 0) == (direction > 0)) ? min(abs(current) * 2, 8) : 1
        if direction > 0, duration > 0, currentTime >= duration - 0.02 { seek(to: 0) }
        player.rate = speed * Float(direction)
        setPlaying(player.rate != 0)
        return true
    }

    /// The shuttle speed, signed: 2 is forward at double speed.
    var rate: Float { player.rate }

    /// Moves to project time `seconds`; a held moment is entered at the start of its hold.
    func seek(to seconds: Double) {
        let clamped = min(max(seconds, 0), max(duration, 0))
        seek(output: timeMap.outputTime(atProject: clamped), showing: clamped)
    }

    /// Steps `frames` output frames, so a slowed stretch or a hold can be stepped through frame by
    /// frame as it plays.
    func step(by frames: Int, frameRate: Double) {
        let output = min(max(outputTime + Double(frames) / frameRate, 0), timeMap.outputDuration)
        seek(output: output, showing: timeMap.projectTime(atOutput: output))
    }

    private func seek(output: Double, showing project: Double) {
        setTime(project)
        outputTime = output
        isSeeking = true
        let time = CMTime(seconds: output, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            MainActor.assumeIsolated { self?.isSeeking = false }
        }
    }

    /// Observation tells every reader of a property about every write, even of the same value; the
    /// periodic observer writes 60 times a second, so both writes are skipped when nothing moved.
    private func setTime(_ seconds: Double) {
        guard seconds != currentTime else { return }
        currentTime = seconds
        onTimeChange?(seconds)
    }

    private func setPlaying(_ playing: Bool) {
        if playing != isPlaying { isPlaying = playing }
    }
}
