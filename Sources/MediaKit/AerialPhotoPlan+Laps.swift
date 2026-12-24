import Foundation
import ProjectModel
import TelemetryKit

// MARK: - Where the laps are

extension AerialPhotoPlan {
    /// Why no session says where a circuit's track is (#965).
    public enum NoLaps: Error, Equatable, Sendable {
        /// No file could be read.
        case unread
        /// Every session is known, and none has a position.
        case noPosition
        /// Some have no position, and the files of the others could not be read.
        case noPositionOrUnread

        /// Both in one, for sessions that say nothing for different reasons.
        func and(_ other: NoLaps?) -> NoLaps {
            other == nil || other == self ? self : .noPositionOrUnread
        }

        /// For whoever pressed a button for a picture.
        public var words: String {
            switch self {
            case .unread:
                "No session here could be read, so the app cannot tell where the track is. Check that a session's file "
                    + "is where it was, and try again."
            case .noPosition:
                "No session here has a GPS position, so the app cannot tell where the track is. Add a session here "
                    + "that was logged with GPS, and try again."
            case .noPositionOrUnread:
                "No session here that could be read has a GPS position, so the app cannot tell where the track is. "
                    + "Check that the other sessions' files are where they were, and try again."
            }
        }
    }

    /// The space the laps of `sessions` took together, for a picture of `circuit` from `sources`. Each group is a
    /// configuration's, and gives the first of its sessions that was driven there. One that was not has no say, unless
    /// none was. `driven` reads the space one session's laps took. It is not asked about a session the Logbook knows to
    /// have no position, whose file, a camera's recording as a rule, would be read for nothing.
    ///
    /// The `sources` must be those that will be asked: laps are at a circuit only as far as one of them reaches.
    @MainActor public static func laps(
        of sessions: [[LogbookEntry]], at circuit: Circuit, from sources: [AerialPhotoSource],
        driven: @MainActor (LogbookEntry) async -> Result<GeoBox, NoLaps>
    ) async -> Result<GeoBox, NoLaps> {
        var together: GeoBox?
        var elsewhere: GeoBox?
        var none: NoLaps?
        for configuration in sessions {
            for entry in configuration {
                switch entry.isWithoutPositions ? .failure(.noPosition) : await driven(entry) {
                case .failure(let why):
                    none = why.and(none)
                    continue
                case .success(let laps):
                    guard AerialPhotoLookup.box(for: laps, at: circuit, from: sources) != nil else {
                        elsewhere = laps
                        continue
                    }
                    together = together?.union(laps) ?? laps
                }
                break
            }
        }
        return (together ?? elsewhere).map(Result.success) ?? .failure(none ?? .unread)
    }

    /// The space the laps of a session read from its file took; `session` is `nil` for one that could not be read.
    public static func driven(in session: TelemetrySession?) -> Result<GeoBox, NoLaps> {
        guard let session else { return .failure(.unread) }
        return AerialPhotoLookup.driven(in: session).map(Result.success) ?? .failure(.noPosition)
    }
}
