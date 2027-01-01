import AVKit
import ProjectModel
import SwiftUI

/// Watch, in a corner's step of the coaching walkthrough (#516): this lap's corner, then the
/// reference lap's, played in the window — Show Me moved a playhead the window itself covered.
struct CornerWatchView: View {
    /// The logbook session shown, whose clips given by hand may still be being lined up (#751);
    /// `nil` for a project.
    var entry: LogbookEntry?
    let load: () async -> WatchFootage

    @State private var playback = WatchPlayback()
    /// Counts Try Again, so that the clip is looked for again (#1016).
    @State private var tries = 0
    private var lineUps = ClipLineUps.shared
    @Environment(\.openWindow) private var openWindow

    init(entry: LogbookEntry? = nil, load: @escaping () async -> WatchFootage) {
        self.entry = entry
        self.load = load
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let clips = playback.clips, !clips.isEmpty {
                VideoPlayer(player: playback.player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityIdentifier("coaching.walkthrough.player")
                HStack(alignment: .firstTextBaseline) {
                    Button(playback.playing == nil ? "Watch" : "Watch Again", systemImage: "play.fill") {
                        playback.play()
                    }
                    .help(clips.count > 1 ? "Play this lap's corner, then the other lap's" : "Play this lap's corner")
                    .accessibilityIdentifier("coaching.walkthrough.watch")
                    Spacer()
                    Text(playback.playing.map { clips[$0].title } ?? clips.map(\.title).joined(separator: ", then "))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("coaching.walkthrough.watching")
                }
                // Part of what Watch has is in a file that is missing (#1086).
                if case .filesNotFound = playback.problem, let problem = playback.problem { cannotOpen(problem) }
            } else if playback.clips != nil {
                noVideo
            } else {
                ProgressView().controlSize(.small)
            }
        }
        // Looked for again each time one of the session's clips has been lined up with it, and on Try Again.
        .task(id: [entry.map { lineUps.finished[$0.id] ?? 0 } ?? 0, tries]) { await playback.load(await load()) }
        .onDisappear { playback.stop() }
    }
}

extension CornerWatchView {
    /// Why there is nothing to watch: a clip given to the session by hand is still being lined up
    /// with it, or could not be (#751); the clip that covers the corner cannot be opened (#1016);
    /// else no clip covers it.
    @ViewBuilder private var noVideo: some View {
        if let problem = playback.problem {
            cannotOpen(problem)
        } else {
            notCovered
        }
    }

    /// The clip that covers the corner is lined up, and its file is not where it was or cannot be read.
    private func cannotOpen(_ problem: MissingPicture) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.words(problem))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coaching.walkthrough.cannotOpen")
            if problem != .unreadable {
                Button("Try Again") { tries += 1 }
                    .controlSize(.small)
                    .help("Look for the clip again")
                    .accessibilityIdentifier("coaching.walkthrough.openAgain")
            }
        }
    }

    private static func words(_ problem: MissingPicture) -> String {
        switch problem {
        case .notFound:
            "The clip of this corner could not be found where it was. Put the file back, then try again."
        case .filesNotFound(let names):
            "The clip's \(MissingPicture.couldNotBeFound(names)). Put \(names.count == 1 ? "the file" : "the files") "
                + "back, then try again."
        default: "The picture of the clip that covers this corner cannot be read."
        }
    }

    @ViewBuilder private var notCovered: some View {
        switch entry.flatMap({ lineUps.state(ofSession: $0.id) }) {
        case .working(let progress):
            HStack(spacing: 8) {
                Group {
                    if let progress {
                        ProgressView(value: progress).frame(maxWidth: 80)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .accessibilityLabel("Lining Up the Clip")
                Text("Lining the clip up with this session from its sound and movement…")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("coaching.walkthrough.liningUp")
        case .failed(let failure):
            VStack(alignment: .leading, spacing: 6) {
                Text(failure.explanation)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coaching.walkthrough.notLinedUp")
                if failure == .noMatch, let entry {
                    Button("Line Up…") {
                        LogbookModel.shared.lineUp(entry, clip: lineUps.unmatchedClip(of: entry))
                        LogbookWindow.open(openWindow)
                    }
                    .controlSize(.small)
                    .help("Line the clip up with this session in the Logbook")
                    .accessibilityIdentifier("coaching.walkthrough.lineUp")
                }
                if failure == .fileMissing, let entry {
                    Button("Try Again") { lineUps.retry(entry) }
                        .controlSize(.small)
                        .help("Look for the clip again and line it up with this session")
                        .accessibilityIdentifier("coaching.walkthrough.lineUpAgain")
                }
            }
        case nil:
            Text("No clip covers this corner.")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("coaching.walkthrough.noVideo")
        }
    }
}

/// The player behind Watch: each clip from its start to its end, one after the other.
@MainActor @Observable final class WatchPlayback {
    let player = AVPlayer()
    private(set) var clips: [WatchClip]?
    /// Why there is nothing to play, when a clip covers the corner (#1016), or why not all of it (#1086).
    private(set) var problem: MissingPicture?
    /// The clip playing, by its place in `clips`.
    private(set) var playing: Int?
    @ObservationIgnored private var boundary: Any?
    /// Each play counts up, so a clip ending after another play began does not run on.
    @ObservationIgnored private var run = 0

    /// The clips, the first one's opening frame shown. What plays is stopped first: there can be fewer of them now, and
    /// the one playing none of them (#1086).
    func load(_ found: WatchFootage) async {
        stop()
        (clips, problem) = (found.clips, found.problem)
        if let first = found.clips.first { await cue(first) }
    }

    func play() {
        run += 1
        let token = run
        Task { await play(0, token: token) }
    }

    func stop() {
        run += 1
        stopObserving()
        player.pause()
        playing = nil
    }

    private func play(_ index: Int, token: Int) async {
        guard token == run else { return }
        stopObserving()
        guard let clips, clips.indices.contains(index) else {
            player.pause()
            playing = nil
            return
        }
        let clip = clips[index]
        await cue(clip)
        guard token == run else { return }
        playing = index
        boundary = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: Self.time(clip.range.upperBound))], queue: .main
        ) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.play(index + 1, token: token) }
            }
        }
        player.play()
    }

    private func cue(_ clip: WatchClip) async {
        player.pause()
        if player.currentItem !== clip.item { player.replaceCurrentItem(with: clip.item) }
        await player.seek(to: Self.time(clip.range.lowerBound), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func stopObserving() {
        if let boundary { player.removeTimeObserver(boundary) }
        boundary = nil
    }

    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
}
