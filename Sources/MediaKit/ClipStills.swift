import AVFoundation
import CoreGraphics
import ProjectModel

/// Reads single frames of one recording, one at a time.
public protocol ClipStillReading: Sendable {
    /// How long the recording is, seconds.
    var duration: Double { get }
    /// Its later files that cannot be found, whose stretch has no frames (#1086).
    var missing: MissingFiles? { get }
    /// The frame shown `seconds` into the recording. It ends soon after the task is cancelled.
    func still(at seconds: Double) async throws -> CGImage
}

extension ClipStillReading {
    public var missing: MissingFiles? { nil }
}

/// Pictures of a session's clips for **Start/Finish and Sectors…** (#934). It alone holds the clips' files, from
/// `open` to `close`, and it has one frame read at a time: a moment asked for meanwhile takes the place of the one
/// waiting, so along a drag there are as many pictures as the disk gives and the last place always has its own.
@MainActor
public final class ClipStills {
    /// A frame to read.
    public struct Request: Equatable, Sendable {
        public let clip: UUID
        /// Into the recording.
        public let seconds: Double
        /// What is said of it, which goes with the picture and not with what is asked for by then.
        public var caption: PictureCaption

        public init(clip: UUID, seconds: Double, caption: PictureCaption) {
            (self.clip, self.seconds, self.caption) = (clip, seconds, caption)
        }

        func isSameFrame(as other: Request) -> Bool { clip == other.clip && seconds == other.seconds }
    }

    /// Opens a clip's files; `mounting` as in `ClipRecord.resolveFile(mounting:)`.
    public typealias Opener =
        @Sendable (ClipRecord, _ mounting: Bool) async throws(RecordingAsset.OpeningProblem) -> any ClipStillReading

    /// Told of each frame read, or that one could not be.
    public var landed: (Request, CGImage?) -> Void = { _, _ in }
    private let opener: Opener
    private var readers: [UUID: any ClipStillReading] = [:]
    private var waiting: Request?
    private var reading: Task<Void, Never>?
    private var isClosed = false

    public init(opener: @escaping Opener = FileStills.open) { self.opener = opener }

    /// Opens the clip, unless it is open. Its length, or why it has no picture; `nil` when closed meanwhile.
    public func open(_ clip: ClipRecord, mounting: Bool) async -> Result<Double, RecordingAsset.OpeningProblem>? {
        guard !isClosed else { return nil }
        if let known = readers[clip.id] { return .success(known.duration) }
        do {
            let reader = try await opener(clip, mounting)
            guard !isClosed else { return nil }
            readers[clip.id] = reader
            return .success(reader.duration)
        } catch {
            return isClosed ? nil : .failure(error)
        }
    }

    /// The files of an open clip that cannot be found.
    public func missing(of clip: UUID) -> MissingFiles? { readers[clip]?.missing }

    /// Reads the frame when the one being read is done, unless another is asked for before that.
    public func read(_ request: Request) {
        guard !isClosed, readers[request.clip] != nil else { return }
        waiting = request
        guard reading == nil else { return }
        reading = Task {
            while let next = waiting, let reader = readers[next.clip] {
                waiting = nil
                let image = try? await reader.still(at: next.seconds)
                guard !isClosed else { return }
                landed(next, image)
            }
            reading = nil
        }
    }

    /// Takes no more moments, and ends the frame being read before the files are let go; it is not handed on.
    @discardableResult
    public func close() -> Task<Void, Never> {
        isClosed = true
        waiting = nil
        let last = reading
        last?.cancel()
        return Task {
            await last?.value
            reading = nil
            readers = [:]
        }
    }
}

/// The frames of a recording's files, its chapters as one.
public final class FileStills: ClipStillReading {
    public let duration: Double
    public let missing: MissingFiles?
    /// Asked for one frame at a time (`ClipStills`), and told from any thread to stop.
    nonisolated(unsafe) private let generator: AVAssetImageGenerator
    /// The box it is shown in is 240 points wide, on a screen of two pixels a point.
    static let longestSide = 520.0

    public static let open: ClipStills.Opener = { clip, mounting throws(RecordingAsset.OpeningProblem) in
        let opened = try await RecordingAsset.open(clip, mounting: mounting)
        // The files are opened lazily, so whether there is a picture is known only with one of it.
        guard
            let stills = try? await FileStills(
                opened.asset, missing: opened.missing, length: clip.durationSeconds)
        else { throw .unreadable }
        return stills
    }

    /// `length` is the recording's as the Logbook has it, which the files that are there fall short of when its last is
    /// not.
    init(_ asset: AVAsset, missing: MissingFiles? = nil, length: Double? = nil) async throws {
        let played = try await asset.load(.duration).seconds
        duration = missing == nil ? played : max(played, length ?? 0)
        self.missing = missing
        generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: Self.longestSide, height: Self.longestSide)
        _ = try await generator.image(at: .zero)
        // The keyframe near it is four times as fast and up to half a second away: 20 metres at 150 km/h.
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
    }

    public func still(at seconds: Double) async throws -> CGImage {
        try await withTaskCancellationHandler {
            try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 90_000)).image
        } onCancel: {
            generator.cancelAllCGImageGeneration()
        }
    }
}
