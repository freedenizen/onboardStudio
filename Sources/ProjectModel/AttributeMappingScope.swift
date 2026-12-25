import Foundation

/// Which level of an attribute mapping the Attributes window is editing (#192, #932).
///
/// The window's sidebar selects one of these. The first three are the Logbook's: the mapping for all
/// sessions, a car's and a session's own, where which car and which session is the window's
/// `AttributeSubject`. The other two are the video's in front, for its files
/// that do not follow the Logbook (#933). It is a value of its own because the window remembers it between launches (#200), which
/// needs a form that survives a relaunch.
public enum AttributeMappingScope: Hashable, Sendable {
    /// The mapping in Settings: every session and every video that does not set its own.
    case global
    /// The car the window is about.
    case car
    /// The session the window is about.
    case session
    /// The deviations of the video in front.
    case project
    /// One data file of the video in front, for when a file is the exception.
    case input(InputID)

    /// The input this scope is about, when it is about one.
    public var inputID: InputID? {
        if case .input(let id) = self { return id }
        return nil
    }

    /// Whether what it writes is the video's, whose Undo takes it back; the others are the Logbook's.
    public var isVideos: Bool {
        switch self {
        case .project, .input: true
        case .global, .car, .session: false
        }
    }

    /// A string form for window state restoration: `global`, `car`, `session`, `project` or
    /// `input:<UUID>`.
    public var storageValue: String {
        switch self {
        case .global: "global"
        case .car: "car"
        case .session: "session"
        case .project: "project"
        case .input(let id): "input:\(id.rawValue.uuidString)"
        }
    }

    /// Reads `storageValue` back. Anything else is `nil`, so a value written by a later build
    /// falls back to the window's default rather than to a wrong scope.
    public init?(storageValue: String) {
        switch storageValue {
        case "global": self = .global
        case "car": self = .car
        case "session": self = .session
        case "project": self = .project
        default:
            guard storageValue.hasPrefix("input:"),
                let uuid = UUID(uuidString: String(storageValue.dropFirst("input:".count)))
            else { return nil }
            self = .input(InputID(uuid))
        }
    }
}

/// The session or the car of the Logbook the Attributes window was opened on (#932). It stays that one
/// until the window is opened on another: following the Logbook's selection would change what a
/// half-typed column is for.
public enum AttributeSubject: Hashable, Sendable {
    /// A session, and the car it named when the window was last on it: where the window goes when the
    /// session is taken out of the Logbook.
    case session(UUID, car: String)
    case car(String)

    public init(_ entry: LogbookEntry) {
        self = .session(entry.id, car: entry.car.trimmingCharacters(in: .whitespaces))
    }

    /// The car's name; `nil` for a session that names none.
    public var car: String? {
        switch self {
        case .session(_, let car), .car(let car): car.isEmpty ? nil : car
        }
    }

    public var sessionID: UUID? {
        if case .session(let id, _) = self { return id }
        return nil
    }

    /// What the window opens on: the car, since a logger's wiring belongs to it, and the session when
    /// it names none.
    public var openingScope: AttributeMappingScope { car == nil ? .session : .car }

    public var storageValue: String {
        switch self {
        case .session(let id, let car): "session:\(id.uuidString):\(car)"
        case .car(let name): "car:\(name)"
        }
    }

    public init?(storageValue: String) {
        let parts = storageValue.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "car":
            guard !parts[1].isEmpty else { return nil }
            self = .car(String(parts[1]))
        case "session":
            let rest = parts[1].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard rest.count == 2, let id = UUID(uuidString: String(rest[0])) else { return nil }
            self = .session(id, car: String(rest[1]))
        default: return nil
        }
    }

    /// The sessions whose file can say what the logger writes, the one to try first at the front: the
    /// session itself and no other, a car's from the newest, or with no subject every session's.
    public static func sessionsToRead(for subject: AttributeSubject?, in entries: [LogbookEntry]) -> [LogbookEntry] {
        switch subject {
        case .session(let id, _): entries.filter { $0.id == id }
        case .car(let name): newestFirst(entries.filter { Garage.same($0.car, name) })
        case nil: newestFirst(entries)
        }
    }

    private static func newestFirst(_ entries: [LogbookEntry]) -> [LogbookEntry] {
        entries.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }
}

/// What the Attributes window shows: what it remembers, less what is not there any more (#200, #932).
///
/// A level that has gone is not made another one. The window would go on taking edits, for a level nobody
/// chose: all sessions, most often, which every session and every video reads.
public struct AttributeWindowPlace: Hashable, Sendable {
    public var subject: AttributeSubject?
    /// The level being edited; `nil` when the one chosen is not there any more, until another is chosen.
    public var scope: AttributeMappingScope?
    /// What became of the level that was chosen, while `scope` is `nil`.
    public var loss: Loss?

    public enum Loss: Hashable, Sendable {
        case carGone(String)
        case sessionGone
        /// The session was given another car, or none, while its car's mapping was on show.
        case sessionMoved(from: String, to: String?)
        case videoClosed
        case fileGone
        /// What the video, or the file of it, mapped is mapped in the Logbook now (#933).
        case followsLogbook
        /// A car or a session was chosen, and which one is not known.
        case unknown
    }

    /// `carOfSession` gives the car a session of the Logbook names, `nil` when the session is gone;
    /// `video` is what of the video in front is mapped in the video, `nil` with none open.
    public init(
        subject stored: AttributeSubject?, scope storedScope: AttributeMappingScope?,
        carOfSession: (UUID) -> String?, isKnownCar: (String) -> Bool, video: VideoMappingLevels?
    ) {
        switch stored {
        case .session(let id, let last):
            if let car = carOfSession(id) {
                subject = .session(id, car: car.trimmingCharacters(in: .whitespaces))
            } else {
                subject = !last.isEmpty && isKnownCar(last) ? .car(last) : nil
            }
        case .car(let name): subject = isKnownCar(name) ? stored : nil
        case nil: subject = nil
        }
        loss =
            switch storedScope {
            case .car: Self.lossOfCar(stored, now: subject)
            case .session: stored?.sessionID == nil ? .unknown : subject?.sessionID == nil ? .sessionGone : nil
            case .project: video.map { $0.hasVideoLevel ? nil : .followsLogbook } ?? .videoClosed
            case .input(let id): video.map { Self.lossOfFile(id, in: $0) } ?? .videoClosed
            case .global, nil: nil
            }
        scope = loss == nil ? storedScope ?? .global : nil
    }

    private static func lossOfFile(_ id: InputID, in video: VideoMappingLevels) -> Loss? {
        if video.files.contains(id) { return nil }
        return video.followers[id] == nil ? .fileGone : .followsLogbook
    }

    private static func lossOfCar(_ stored: AttributeSubject?, now subject: AttributeSubject?) -> Loss? {
        guard let last = stored?.car else { return .unknown }
        if let car = subject?.car, Garage.same(car, last) { return nil }
        return subject?.sessionID == nil ? .carGone(last) : .sessionMoved(from: last, to: subject?.car)
    }
}
