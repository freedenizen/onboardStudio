import Foundation

/// Where a row of the Attributes window is written (#932), told apart from every other place it could
/// be: a field is drawn for one, and what was typed in it goes there or nowhere.
public enum AttributeLevel: Hashable, Sendable {
    case logbook(LogbookMappingPlace)
    /// A video's own, or one of its data files'.
    case video(ObjectIdentifier, InputID?)

    /// The same level after these renames.
    public func following(_ renames: some Sequence<Garage.Rename>) -> AttributeLevel {
        guard case .logbook(.car(let name)) = self else { return self }
        return .logbook(.car(Garage.name(of: name, after: renames)))
    }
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

extension Garage {
    /// A car given another name, or made one with another car.
    public struct Rename: Hashable, Sendable {
        public var old: String
        public var new: String

        public init(_ old: String, to new: String) {
            self.old = old
            self.new = new
        }
    }

    /// The cars whose name differs between two readings of the garage, known by their records: a rename,
    /// and one taken back.
    public static func renames(from old: [Car], to new: [Car]) -> [Rename] {
        old.compactMap { car in
            new.first { $0.id == car.id && $0.name != car.name }.map { Rename(car.name, to: $0.name) }
        }
    }

    /// What the car is called after these renames, the oldest first.
    public static func name(of car: String, after renames: some Sequence<Rename>) -> String {
        renames.reduce(car) { same($0, $1.old) ? $1.new : $0 }
    }
}

extension AttributeSubject {
    /// The same session or car after these renames.
    public func following(_ renames: some Sequence<Garage.Rename>) -> AttributeSubject {
        switch self {
        case .session(let id, let car): .session(id, car: Garage.name(of: car, after: renames))
        case .car(let name): .car(Garage.name(of: name, after: renames))
        }
    }
}

/// What the Attributes window's reading of a session depends on: when it changes, the file is read, or
/// what is kept of it looked up, again (#932).
public struct AttributeSampleRequest: Hashable, Sendable {
    private var ids: [UUID]
    private var files: [LogbookEntry.SourceFile]
    private var own: [AttributeMappingTable]
    /// A session given another car is read with that car's mapping.
    private var cars: [String]
    private var mappings: LogbookMappings

    public init(_ candidates: [LogbookEntry], mappings: LogbookMappings) {
        ids = candidates.map(\.id)
        files = candidates.map(\.file)
        own = candidates.map(\.ownMapping)
        cars = candidates.map(\.car)
        self.mappings = mappings
    }
}
