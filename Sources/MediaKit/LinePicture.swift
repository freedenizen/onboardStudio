import CoreGraphics
import Foundation
import Observation
import ProjectModel
import TelemetryKit

/// The clip's picture of the place that was touched last in **Start/Finish and Sectors…** (#934): the dot, the
/// start/finish line or a gate, at the moment the car was there. It only looks: nothing is kept, and no clip is lined
/// up for it. The last picture stays until the next is read, with the words of the moment it shows.
@MainActor @Observable
public final class LinePicture {
    /// A frame and what is said of it.
    public struct Picture {
        public let image: CGImage
        public let caption: PictureCaption
    }

    /// The session's clips; `nil` until they are open, and for a session without any.
    public private(set) var clips: ClipsOnDrive?
    public private(set) var picture: Picture?
    /// Why there is no picture of the place; `nil` when there is, or will be.
    public private(set) var missing: MissingPicture?
    /// The picture has been behind for long enough to say so.
    public private(set) var isLate = false

    /// The clips' files are being opened.
    public private(set) var isOpening = false

    /// The moment shown last, which decides between two that are as near.
    public private(set) var moment: Double?
    @ObservationIgnored private var place: (name: String, moment: Double?)?
    /// The frame the place is to have; `nil` where it has none.
    @ObservationIgnored private var wanted: ClipStills.Request?
    @ObservationIgnored private var isWaiting = false
    @ObservationIgnored private var lateness: Task<Void, Never>?
    @ObservationIgnored private let stills: ClipStills
    @ObservationIgnored private let patience: Duration

    /// `patience` is how long a picture may take before it is said to be behind.
    public init(stills: ClipStills = ClipStills(), patience: Duration = .milliseconds(300)) {
        (self.stills, self.patience) = (stills, patience)
        stills.landed = { [weak self] in self?.take($1, of: $0) }
    }

    /// Whether there is a place for a picture: one can be shown, or will be once its clip is open or lined up.
    public var hasRoom: Bool { clips.map { $0.whyNone == nil } ?? false }

    /// Opens the clips' files, `records` being the Logbook's of the same clips, and shows the place there is. No disk
    /// or server is mounted for it: opening the sheet asks nobody for a password.
    public func open(_ found: ClipsOnDrive, _ records: [ClipRecord]) async {
        guard !found.clips.isEmpty else { return }
        var found = found
        found.chosen = clips?.chosen
        clips = found
        isOpening = true
        for record in records where found.clips.contains(where: { $0.id == record.id && $0.start != nil }) {
            switch await stills.open(record, mounting: false) {
            case .success(let duration): found.opened(record.id, duration: duration)
            case .failure(.fileMissing): found.failed(record.id, .notFound)
            case .failure(.unreadable): found.failed(record.id, .unreadable)
            case nil: return
            }
        }
        found.chosen = clips?.chosen
        clips = found
        isOpening = false
        if let place { show(place.name, at: place.moment) }
    }

    /// Shows the place called `name`, "gate 2", where the car is at `moment`; `nil` is a line it does not come to.
    public func show(_ name: String, at moment: Double?) {
        place = (name, moment)
        // Kept while the car does not come to the line, for when it does again.
        if let moment { self.moment = moment }
        guard let clips, !isOpening else { return }
        switch clips.answer(at: moment) {
        case .none(let why):
            (missing, picture, wanted, isWaiting) = (why, nil, nil, false)
            expectPicture(false)
        case .picture(let clip, let seconds):
            missing = nil
            let caption = PictureCaption(
                place: name, clip: clip, into: (moment ?? 0) - clips.stretch.lowerBound, isLap: clips.isLap)
            ask(for: ClipStills.Request(clip: clip.id, seconds: seconds, caption: caption))
        }
    }

    /// Shows another camera of those that ran at once.
    public func choose(_ clip: UUID?) {
        clips?.chosen = clip
        if let place { show(place.name, at: place.moment) }
    }

    /// Lets the files go.
    public func close() {
        expectPicture(false)
        stills.close()
    }

    private func ask(for request: ClipStills.Request) {
        let isSame = wanted?.isSameFrame(as: request) ?? false
        wanted = request
        guard !isSame else {
            // The same frame under another name: the gates were numbered again.
            if !isWaiting, let picture { self.picture = Picture(image: picture.image, caption: request.caption) }
            return
        }
        isWaiting = true
        expectPicture(true)
        stills.read(request)
    }

    /// A frame passed through in a drag is worth seeing, until the place has none.
    private func take(_ image: CGImage?, of request: ClipStills.Request) {
        guard let wanted else { return }
        let isLast = wanted.isSameFrame(as: request)
        if isLast { isWaiting = false }
        expectPicture(!isLast, anew: true)
        if let image {
            picture = Picture(image: image, caption: isLast ? wanted.caption : request.caption)
        } else if isLast {
            // Where a recording's sound is longer than its picture, its last moments have none.
            (missing, picture) = (.notThen, nil)
        }
    }

    /// Says that the picture is behind when none has come for a while.
    private func expectPicture(_ isExpected: Bool, anew: Bool = false) {
        if !isExpected || anew {
            lateness?.cancel()
            (lateness, isLate) = (nil, false)
        }
        guard isExpected, lateness == nil else { return }
        lateness = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled { self?.isLate = true }
        }
    }
}
