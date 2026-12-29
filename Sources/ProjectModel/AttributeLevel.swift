import Foundation

/// Where a row of the Attributes window is written (#932), told apart from every other place it could
/// be: a field is drawn for one, and what was typed in it goes there or nowhere.
public enum AttributeLevel: Hashable, Sendable {
    case logbook(LogbookMappingPlace)
    /// A video's own, or one of its data files'.
    case video(ObjectIdentifier, InputID?)
}

extension AttributeWindowPlace {
    /// The level an edit goes to; `nil` while there is none to edit. `video` is the one in front.
    public func level(inVideo video: ObjectIdentifier?) -> AttributeLevel? {
        switch scope {
        case .global: .logbook(.allSessions)
        case .car: subject?.car.map { .logbook(.car($0)) }
        case .session: subject?.sessionID.map { .logbook(.session($0)) }
        case .project: video.map { .video($0, nil) }
        case .input(let id): video.map { .video($0, id) }
        case nil: nil
        }
    }
}

/// The level a row of the Attributes window was drawn for. A field may write late, as it loses the
/// keyboard or goes away, when the window is on another level already.
public struct DrawnLevel: Hashable, Sendable {
    public var level: AttributeLevel?
    /// Which choice of the driver's it was drawn under (`FollowedSubject.choice`).
    public var choice: Int

    public init(_ level: AttributeLevel?, choice: Int) {
        self.level = level
        self.choice = choice
    }

    /// Where what was typed goes with the window on `now`: the same level, by the name its car has now, or
    /// nowhere.
    public func target(now: DrawnLevel) -> AttributeLevel? {
        guard choice == now.choice, let level, let current = now.level else { return nil }
        // Under one choice the car is one car, whatever it is called.
        if case .logbook(.car) = level, case .logbook(.car) = current { return current }
        return level == current ? current : nil
    }
}

/// What the Attributes window's reading of a session depends on: when it changes, the file is read, or
/// what is kept of it looked up, again (#932).
public struct AttributeSampleRequest: Hashable, Sendable {
    private var ids: [UUID]
    private var files: [LogbookEntry.SourceFile]
    /// The other loggers read with each (#936).
    private var loggers: [[LogbookEntry.SourceFile]]
    private var own: [AttributeMappingTable]
    /// How each is worked on (#935): its car's is in `mappings`.
    private var processing: [DataProcessing]
    /// A session given another car is read with that car's mapping.
    private var cars: [String]
    private var mappings: LogbookMappings

    public init(_ candidates: [LogbookEntry], mappings: LogbookMappings) {
        ids = candidates.map(\.id)
        files = candidates.map(\.file)
        loggers = candidates.map(\.linedUpFiles)
        own = candidates.map(\.ownMapping)
        processing = candidates.map(\.ownProcessing)
        cars = candidates.map(\.car)
        self.mappings = mappings
    }
}
