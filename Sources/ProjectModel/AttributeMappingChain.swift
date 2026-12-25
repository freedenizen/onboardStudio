import Foundation

/// The levels an attribute's mapping is resolved through, from the one a control edits down to what the
/// file says (#932): what a row of the Attributes window reads, and what lets it say of every value it
/// did not set itself where that value comes from.
///
/// The Logbook's chain and a video's have different levels and the same rule, field by field
/// (`AttributeMapping.resolved(under:)`), so one row serves both.
public struct AttributeMappingChain: Hashable, Sendable {
    /// Where a value comes from, seen from the level being edited.
    public enum Origin: Hashable, Sendable {
        /// The level being edited.
        case here
        case car, allSessions, video
        /// No level: what the importer made of the file.
        case data

        /// "from this car": how a control describes a value it did not itself set.
        public var phrase: String {
            switch self {
            case .here: "set here"
            case .car: "from this car"
            case .allSessions: "from all sessions"
            case .video: "from this video"
            case .data: "from the data"
            }
        }
    }

    public struct Level: Hashable, Sendable {
        public var origin: Origin
        public var table: AttributeMappingTable

        public init(_ origin: Origin, _ table: AttributeMappingTable) {
            self.origin = origin
            self.table = table
        }
    }

    /// What the level being edited sets itself.
    public var own: AttributeMappingTable
    /// The levels it follows, nearest first.
    public var above: [Level]
    /// Attributes a nearer level has an opinion about, such as the session's while its car's are being
    /// edited: listed, though their mapping is not this level's.
    public var alsoMapped: Set<String>

    public init(own: AttributeMappingTable, above: [Level] = [], alsoMapped: Set<String> = []) {
        self.own = own
        self.above = above
        self.alsoMapped = alsoMapped
    }

    /// What the level would read if it set nothing: what clearing its row leaves in force.
    public func inherited(_ role: String) -> AttributeMapping {
        above.reduce(AttributeMapping()) { $0.resolved(under: $1.table[role]) }
    }

    public func resolved(_ role: String) -> AttributeMapping { own[role].resolved(under: inherited(role)) }

    public func origin(of field: AttributeMappingField, for role: String) -> Origin {
        ([Level(.here, own)] + above).first { $0.table[role].sets(field) }?.origin ?? .data
    }

    /// The first level above that sets the field, or the data.
    public func inheritedOrigin(of field: AttributeMappingField, for role: String) -> Origin {
        above.first { $0.table[role].sets(field) }?.origin ?? .data
    }

    /// Every attribute any level has an opinion about.
    public var mappedRoles: Set<String> {
        above.reduce(alsoMapped.union(own.rows.keys)) { $0.union($1.table.rows.keys) }
    }

    /// Where the values a row shows come from, in words: "from this car" when all come from one place,
    /// "column from this car, display unit set here" when they do not, and `nil` when the row set all of
    /// them itself, as its own controls show.
    public func provenance(of role: String, showing fields: [AttributeMappingField]) -> String? {
        let origins = fields.map { (field: $0, origin: origin(of: $0, for: role)) }
        guard let first = origins.first?.origin else { return nil }
        if origins.allSatisfy({ $0.origin == first }) { return first == .here ? nil : first.phrase }
        var order: [Origin] = []
        for origin in origins.map(\.origin) where !order.contains(origin) { order.append(origin) }
        return order.map { origin in
            let names = origins.filter { $0.origin == origin }.map(\.field.noun)
            return "\(names.formatted(.list(type: .and).locale(Locale(identifier: "en")))) \(origin.phrase)"
        }.joined(separator: ", ")
    }
}

extension AttributeMappingField {
    /// The field in a sentence about where it comes from.
    var noun: String {
        switch self {
        case .source: "column"
        case .sourceUnit: "unit"
        case .displayUnit: "display unit"
        case .threshold: "level"
        }
    }
}

extension AttributeMapping {
    public func sets(_ field: AttributeMappingField) -> Bool {
        switch field {
        case .source: source != nil
        case .sourceUnit: sourceUnit != nil
        case .displayUnit: displayUnit != nil
        case .threshold: threshold != nil
        }
    }
}

// MARK: - The two chains

extension AttributeMappingResolver {
    /// The video's chain — file, video, all sessions — seen from the level `scope` edits. All videos
    /// and all sessions follow one table.
    public func chain(editing scope: AttributeMappingScope) -> AttributeMappingChain {
        switch scope {
        case .input: AttributeMappingChain(own: input, above: [.init(.video, project), .init(.allSessions, global)])
        case .project:
            AttributeMappingChain(
                own: project, above: [.init(.allSessions, global)], alsoMapped: Set(input.rows.keys))
        case .global, .car, .session:
            AttributeMappingChain(own: global, alsoMapped: Set(input.rows.keys).union(project.rows.keys))
        }
    }
}

extension LogbookMappings {
    /// The Logbook's chain — session, car, all sessions — seen from the level `scope` edits. `session`
    /// is the session's own table, empty with none on show; `car` is empty for a session with no car.
    public func chain(
        editing scope: AttributeMappingScope, session: AttributeMappingTable, car: String
    ) -> AttributeMappingChain {
        let ofCar = car.isEmpty ? AttributeMappingTable() : ownTable(ofCar: car)
        let carLevel: [AttributeMappingChain.Level] = car.isEmpty ? [] : [.init(.car, ofCar)]
        switch scope {
        case .session: return AttributeMappingChain(own: session, above: carLevel + [.init(.allSessions, allSessions)])
        case .car:
            return AttributeMappingChain(
                own: ofCar, above: [.init(.allSessions, allSessions)], alsoMapped: Set(session.rows.keys))
        case .global, .project, .input:
            return AttributeMappingChain(
                own: allSessions, alsoMapped: Set(session.rows.keys).union(ofCar.rows.keys))
        }
    }

    // MARK: - Moving a row up

    /// What moving a row to a level above comes to.
    public enum Move: Hashable, Sendable {
        /// The edits that do it, for one step of Undo.
        case offered([LogbookMappingEdit])
        /// Not offered: the car sets some of the attribute itself, which would then be in force here.
        case carSetsItsOwn
    }

    /// Moves what a session or a car sets for `role` up to its car or to all sessions: its fields go
    /// over the ones there, and its own row is cleared, so it follows the level it was moved to. Offered
    /// only when what the row was set for reads the same after it as before. `nil` when there is nothing
    /// to move, or the level is not above.
    public func move(
        _ role: String, from place: LogbookMappingPlace, session: AttributeMappingTable, car: String,
        to target: LogbookMappingPlace
    ) -> Move? {
        let ofCar = car.isEmpty ? AttributeMapping() : ownTable(ofCar: car)[role]
        let own: AttributeMapping
        let between: AttributeMapping
        let old: AttributeMapping
        switch (place, target) {
        case (.session, .car): (own, between, old) = (session[role], AttributeMapping(), ofCar)
        case (.session, .allSessions): (own, between, old) = (session[role], ofCar, allSessions[role])
        case (.car, .allSessions): (own, between, old) = (ofCar, AttributeMapping(), allSessions[role])
        default: return nil
        }
        guard !own.isAutomatic else { return nil }
        let moved = own.resolved(under: old)
        guard between.resolved(under: moved) == own.resolved(under: between).resolved(under: old) else {
            return .carSetsItsOwn
        }
        return .offered([
            LogbookMappingEdit(at: place, rows: [role: AttributeMapping()]),
            LogbookMappingEdit(at: target, rows: [role: moved]),
        ])
    }
}
