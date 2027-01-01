import Foundation
import TelemetryKit

/// The clips of a session along its drive (#934): which one has the picture of a moment, or why none does. It asks
/// where a clip is and never has one lined up: that is kept in the Logbook, and videos follow it.
public struct ClipsOnDrive: Equatable, Sendable {
    /// One recording, all its chapters.
    public struct Clip: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let name: String
        /// The session's own second at its first frame; `nil` when nothing places it.
        public let start: Double?
        public fileprivate(set) var duration: Double
        public let placement: ClipRecord.Placement
        /// Why it shows nothing wherever it runs; `nil` when it does.
        public fileprivate(set) var problem: MissingPicture?
        /// Its recording's later files that are not there (#1086).
        fileprivate var missing: MissingFiles?

        /// Why it does not show `moment`, which it runs at.
        fileprivate func problem(at moment: Double) -> MissingPicture? {
            if let problem { return problem }
            guard let start, let missing, missing.contains(moment - start) else { return nil }
            return .filesNotFound(missing.names)
        }

        fileprivate func runs(at moment: Double) -> Bool {
            guard let start else { return false }
            return moment >= start && moment < start + duration
        }

        fileprivate func runs(in stretch: ClosedRange<Double>) -> Bool {
            guard let start else { return false }
            return start < stretch.upperBound && start + duration > stretch.lowerBound
        }
    }

    public enum Answer: Equatable, Sendable {
        /// The clip that has the moment, that many seconds into the recording.
        case picture(Clip, seconds: Double)
        case none(MissingPicture)
    }

    /// The first to start first, those that nothing places last.
    public private(set) var clips: [Clip]
    /// The stretch looked at: the best lap, else the whole drive.
    public let stretch: ClosedRange<Double>
    public let isLap: Bool
    /// The camera chosen where two ran at once: shown wherever it runs.
    public var chosen: UUID?

    /// `lineUps` is how lining up stands with those it was tried for, by clip.
    public init(
        _ records: [ClipRecord], of entry: LogbookEntry, session: TelemetrySession, stretch: ClosedRange<Double>,
        isLap: Bool, lineUps: [UUID: MissingPicture.LineUp] = [:]
    ) {
        (self.stretch, self.isLap) = (stretch, isLap)
        clips =
            records.map { record in
                let placement = record.placement(in: entry, session)
                // A session read from the recording counts from its first frame, as a video that follows it has it.
                let start = placement == .ownSession ? 0 : record.start(inSession: entry.id, session)
                return Clip(
                    id: record.id, name: record.name, start: start, duration: max(record.durationSeconds ?? 0, 0),
                    placement: placement,
                    problem: start == nil ? Self.whyNotPlaced(lineUps[record.id]) : nil)
            }
            .sorted { ($0.start ?? .infinity) < ($1.start ?? .infinity) }
    }

    private static func whyNotPlaced(_ lineUp: MissingPicture.LineUp?) -> MissingPicture {
        lineUp.map { MissingPicture(lineUp: $0, sessionHasClips: true) } ?? .notLinedUp
    }

    /// The clip's files are open: `duration` is what they have, which a clip may have been added without.
    /// `missing` is the stretch of it that they do not, where some of them are missing.
    public mutating func opened(_ id: UUID, duration: Double, missing: MissingFiles? = nil) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        (clips[index].duration, clips[index].missing) = (duration, missing)
    }

    /// The clip's files are not there, or have no picture.
    public mutating func failed(_ id: UUID, _ problem: MissingPicture) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[index].problem = problem
    }

    /// Why no picture can be shown wherever the car is; `nil` when one can, or will once its clip is lined up.
    public var whyNone: MissingPicture? {
        guard !clips.contains(where: { $0.problem == nil || $0.problem == .liningUp }) else { return nil }
        // One that is placed is nearer to being seen than one that is not, and comes first.
        return clips.first?.problem ?? .noVideo
    }

    /// Two cameras ran at once in the stretch, so there is one to choose. Recordings one after the other may overlap by
    /// what a camera's clock is off.
    public var hasSeveralCameras: Bool {
        let shown = clips.filter { $0.problem == nil }
        return shown.indices.contains { index in
            shown[..<index].contains { earlier in
                guard let first = earlier.start, let second = shown[index].start else { return false }
                let end = min(first + earlier.duration, second + shown[index].duration, stretch.upperBound)
                return end - max(second, stretch.lowerBound) > 1
            }
        }
    }

    /// The clips that have the moment.
    public func offered(at moment: Double) -> [Clip] {
        clips.filter { $0.runs(at: moment) && $0.problem(at: moment) == nil }
    }

    /// The one of them that is shown: the camera chosen, else the first to start.
    public func shown(at moment: Double) -> Clip? {
        let offered = offered(at: moment)
        return offered.first { $0.id == chosen } ?? offered.first
    }

    /// The picture of `moment`, or why there is none; `nil` is a line that the car does not come to.
    public func answer(at moment: Double?) -> Answer {
        if let whyNone { return .none(whyNone) }
        guard let moment else { return .none(.notCrossed) }
        if let clip = shown(at: moment) {
            return .picture(clip, seconds: moment - (clip.start ?? 0))
        }
        if let problem = clips.first(where: { $0.runs(at: moment) })?.problem(at: moment) { return .none(problem) }
        if clips.contains(where: { $0.problem == .liningUp }) { return .none(.liningUp) }
        let isAnyLap = isLap && !clips.contains { $0.problem == nil && $0.runs(in: stretch) }
        return .none(isAnyLap ? .notCovered : .notThen)
    }
}

/// What is said of the picture shown: of the moment it shows, never of the one still being read.
public struct PictureCaption: Equatable, Sendable {
    /// "the start/finish line", "gate 2".
    public var place: String
    public var clip: ClipsOnDrive.Clip
    /// Seconds into the lap or the drive.
    public var into: Double
    public var isLap: Bool

    public init(place: String, clip: ClipsOnDrive.Clip, into: Double, isLap: Bool) {
        (self.place, self.clip, self.into, self.isLap) = (place, clip, into, isLap)
    }

    /// "At gate 2. Lined up by the camera's clock (GoPro GPS clock).": the picture is as exact as that.
    public var words: String { "At \(place). \(clip.placement.sentence)." }

    /// Everything, for VoiceOver.
    public var label: String {
        "Picture from \(clip.name) at \(place), \(TimeParsing.lapTimeString(max(0, into))) into the "
            + (isLap ? "lap" : "drive")
    }
}
