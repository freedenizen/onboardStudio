import CryptoKit
import Foundation

/// Where an attribute mapping of the Logbook is kept (#931): on a session, on a car's record in the
/// garage, or in Settings for all sessions. The order is the order they are asked in.
public enum LogbookMappingPlace: Hashable, Sendable {
    case session(UUID)
    /// By name, as a car is named on days and sessions.
    case car(String)
    case allSessions
}

/// The mapping every session of the Logbook is read with (#931): **its own, then its car's, then the
/// one for all sessions, then what the data says**. Each level fills only the fields the one above it
/// leaves automatic, as a video's own chain does (`AttributeMappingResolver`), which is another chain
/// and is not this one.
///
/// It is for a session's own file. Another logger kept with a session (`LogbookEntry.furtherFiles`,
/// #841) is read by nothing in the Logbook, only by the video it was added to, through that video's
/// chain; a session's or a car's mapping does not reach it.
public struct LogbookMappings: Hashable, Sendable {
    /// The one in Settings.
    public var allSessions: AttributeMappingTable
    /// Each car's that has one, by its name as `Garage.same` compares names.
    private var byCar: [String: AttributeMappingTable]
    /// The calculated fields in Settings (#935), which follow the mapping's levels as they name columns, and
    /// how each car's data is worked on. A session's own is on it, as its mapping is.
    private var fieldsOfAll: DataProcessing
    private var processingByCar: [String: DataProcessing]

    /// `processing` is what is set for all sessions (`DataProcessing.inSettings(_:)`), of which only the
    /// calculated fields are read.
    public init(
        allSessions: AttributeMappingTable = AttributeMappingTable(), processing: DataProcessing = DataProcessing(),
        cars: [Car] = []
    ) {
        self.allSessions = allSessions
        fieldsOfAll = DataProcessing(calculatedFields: processing.calculatedFields)
        processingByCar = Dictionary(
            cars.filter { !$0.processing.isEmpty }.map { (Self.key($0.name), $0.processing) },
            uniquingKeysWith: { first, _ in first })
        byCar = Dictionary(
            cars.filter { !$0.attributeMappings.isEmpty }.map { (Self.key($0.name), $0.attributeMappings) },
            uniquingKeysWith: { first, _ in first })
    }

    private static func key(_ car: String) -> String { car.trimmingCharacters(in: .whitespaces).lowercased() }

    /// What is set for a car itself, whether or not a session names it.
    public func ownTable(ofCar name: String) -> AttributeMappingTable {
        byCar[Self.key(name)] ?? AttributeMappingTable()
    }

    /// The mapping in force for a car's sessions that have none of their own.
    public func inForce(forCar name: String) -> AttributeMappingTable {
        ownTable(ofCar: name).filled(from: allSessions)
    }

    /// The mapping in force for a session: what its file is read with.
    public func inForce(for entry: LogbookEntry) -> AttributeMappingTable {
        entry.ownMapping.filled(from: inForce(forCar: entry.car))
    }

    /// How a session's data is worked on as its file is read (#935): its own, then its car's, then for the
    /// calculated fields those of all sessions. What no level sets is `nil`, and is as a file always was read
    /// (`DataInputSettings.takeProcessing(_:)`).
    public func processing(for entry: LogbookEntry) -> DataProcessing {
        entry.ownProcessing.filled(from: processing(forCar: entry.car))
    }

    /// The same for a car's sessions that set nothing of their own.
    public func processing(forCar name: String) -> DataProcessing {
        ownProcessing(ofCar: name).filled(from: fieldsOfAll)
    }

    /// What is set for a car itself, whether or not a session names it.
    public func ownProcessing(ofCar name: String) -> DataProcessing {
        processingByCar[Self.key(name)] ?? DataProcessing()
    }

    /// The sessions whose kept figures were read with another mapping than the one in force now, each
    /// with the key of that one. One whose file could not be read with it is not among them.
    public func due(in entries: [LogbookEntry]) -> [UUID: String] {
        let keys = readingKeys(of: entries)
        let due = entries.filter { entry in keys[entry.id].map(entry.needsReading(withMapping:)) ?? false }
        return Dictionary(due.map { ($0.id, keys[$0.id] ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    /// The mapping in force for each session, by its `readingKey`. Taken before some sessions are read
    /// and again after, it says whether what was read is still what the Logbook would read.
    public func readingKeys(of entries: [LogbookEntry]) -> [UUID: String] {
        // A season of one car asks for one table, and working its key out is the slow part.
        var ofCars: [String: String] = [:]
        var keys: [UUID: String] = [:]
        for entry in entries {
            let car = Self.key(entry.car)
            if entry.ownMapping.isEmpty {
                let key = ofCars[car] ?? inForce(for: entry).readingKey
                ofCars[car] = key
                keys[entry.id] = key
            } else {
                keys[entry.id] = inForce(for: entry).readingKey
            }
        }
        return keys
    }
}

extension AttributeMappingTable {
    /// This table with every field it leaves automatic taken from `below`: one step of a chain, and how
    /// two spellings of a car made one keep both mappings.
    public func filled(from below: AttributeMappingTable) -> AttributeMappingTable {
        guard !below.isEmpty else { return self }
        guard !isEmpty else { return below }
        var filled = self
        for role in below.rows.keys { filled[role] = self[role].resolved(under: below[role]) }
        return filled
    }

    /// Short text that is the same for two tables that read a file alike, and empty for one that leaves
    /// the file as it is: the column, the unit it is in and its sign. What a gauge shows a value in, and
    /// the level a state counts as on at, change no reading and are not in it.
    ///
    /// `roles` and `units` are a video's older, column-keyed overrides, which read a file too.
    public func readingKey(roles: [String: String] = [:], units: [String: String] = [:]) -> String {
        struct Row: Encodable {
            var source: String?
            var unit: String?
            var reversed: Bool
        }
        struct Reading: Encodable {
            var rows: [String: Row]
            var roles: [String: String]
            var units: [String: String]
        }
        let reading = rows.compactMapValues { row -> Row? in
            let read = Row(source: row.source, unit: row.sourceUnit, reversed: row.reversed == true)
            return read.source == nil && read.unit == nil && !read.reversed ? nil : read
        }
        guard !(reading.isEmpty && roles.isEmpty && units.isEmpty) else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(Reading(rows: reading, roles: roles, units: units)) else { return "" }
        return SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public var readingKey: String { readingKey() }

    /// The mapping for all sessions, and all videos: the one in Settings.
    public static func inSettings(_ defaults: UserDefaults = .standard) -> AttributeMappingTable {
        AttributeMappingTable(json: defaults.value(for: Preferences.attributeMappings))
    }

    public func keepInSettings(_ defaults: UserDefaults = .standard) {
        defaults.set(json, for: Preferences.attributeMappings)
    }

    /// The table with these rows put in it; a row that says nothing is taken out.
    public func setting(_ rows: [String: AttributeMapping]) -> AttributeMappingTable {
        var table = self
        for (role, mapping) in rows { table[role] = mapping }
        return table
    }
}

extension Logbook {
    /// The mappings as they are now: the garage's and, unless a test hands its own, the one in Settings.
    public func mappings(
        allSessions: AttributeMappingTable = .inSettings(), processing: DataProcessing = .inSettings()
    ) -> LogbookMappings {
        LogbookMappings(allSessions: allSessions, processing: processing, cars: cars())
    }

    /// The same for a copy a video is to keep (#933): `nil` while the garage cannot be read, since what the
    /// cars say is not known then, and a copy without them would be another mapping.
    public func mappingsIfReadable(
        allSessions: AttributeMappingTable = .inSettings(), processing: DataProcessing = .inSettings()
    ) -> LogbookMappings? {
        carsIfReadable().map { LogbookMappings(allSessions: allSessions, processing: processing, cars: $0) }
    }
}

// MARK: - A session's

extension LogbookEntry {
    /// What is set for this session itself; empty when nothing is.
    public var ownMapping: AttributeMappingTable {
        get { attributeMappings ?? AttributeMappingTable() }
        set { attributeMappings = newValue.isEmpty ? nil : newValue }
    }

    /// Whether its kept figures are to be read again for the mapping whose `readingKey` is `key`: they
    /// were read with another, and its file has not already refused to be read with this one.
    public func needsReading(withMapping key: String) -> Bool {
        (figuresMappingKey ?? "") != key && unreadMappingKey != key
    }

    /// Whether its file was there and could not be read with the mapping whose `readingKey` is `key`,
    /// so its figures are still those of another.
    public func couldNotBeRead(withMapping key: String) -> Bool {
        (figuresMappingKey ?? "") != key && unreadMappingKey == key
    }
}

// MARK: - Changing them

/// Rows written in one level's table: an attribute's new mapping, or one that says nothing to clear it.
/// Several together are one change — a row cleared on a session and written on its car. Or how the data is
/// worked on there (#935), which has the same levels and the same Undo.
public struct LogbookMappingEdit: Hashable, Sendable {
    /// From what it was drawn as to what the driver made of it: only what differs is written, and only where
    /// it still is as drawn (`DataProcessing.changing(_:to:)`).
    public struct Processing: Hashable, Sendable {
        public var old: DataProcessing
        public var new: DataProcessing
    }

    public var place: LogbookMappingPlace
    public var rows: [String: AttributeMapping]
    public var processing: Processing?

    public init(at place: LogbookMappingPlace, rows: [String: AttributeMapping]) {
        self.place = place
        self.rows = rows
    }

    /// The whole table at `place`, now `old`, made `new`: an empty one clears it.
    public init(at place: LogbookMappingPlace, from old: AttributeMappingTable, to new: AttributeMappingTable) {
        self.init(
            at: place,
            rows: Dictionary(uniqueKeysWithValues: Set(old.rows.keys).union(new.rows.keys).map { ($0, new[$0]) }))
    }

    /// What is set at `place` of how the data is worked on, now `old`, made `new`. For all sessions that is the
    /// calculated fields; the rest has no such level and is not written.
    public init(at place: LogbookMappingPlace, from old: DataProcessing, to new: DataProcessing) {
        self.init(at: place, rows: [:])
        processing = Processing(old: old, new: new)
    }

    /// `current`, what is set at `place` now, with the edit made to it.
    func edited(_ current: DataProcessing) -> DataProcessing {
        processing.map { current.changing($0.old, to: $0.new) } ?? current
    }
}

extension Logbook {
    /// Writes the edits of sessions and cars; the ones of all sessions are Settings', which
    /// `changeMappings(_:defaults:)` writes too. A car with no record in the garage gets one.
    /// The figures kept on the sessions reached are left, to be read again (`LogbookMappings.due(in:)`).
    func changeOwnMappings(_ edits: [LogbookMappingEdit]) throws {
        for edit in edits {
            switch edit.place {
            case .session(let id):
                guard var entry = entry(id: id) else { continue }
                let before = entry
                entry.ownMapping = entry.ownMapping.setting(edit.rows)
                entry.ownProcessing = edit.edited(entry.ownProcessing)
                guard entry != before else { continue }
                try save(entry)
            case .car(let name):
                let name = name.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { continue }
                var cars = cars()
                let index = cars.firstIndex { Garage.same($0.name, name) }
                let old = index.map { cars[$0] } ?? Car(name: name)
                var car = old
                car.attributeMappings = old.attributeMappings.setting(edit.rows)
                car.processing = edit.edited(old.processing)
                guard car != old else { continue }
                if let index { cars[index] = car } else { cars.append(car) }
                try saveCars(cars)
            case .allSessions: continue
            }
        }
    }

    /// Writes the edits, each at its own level, and returns what changed as one change, for one step
    /// of Undo: **Change Attribute Mapping** or what it was that changed (`LogbookMappingStep.name`). All of them or none: when
    /// one cannot be written, those before it are put back, so a row on its way from a session to its
    /// car is not lost between them.
    @discardableResult
    public func changeMappings(_ edits: [LogbookMappingEdit], defaults: UserDefaults = .standard) throws
        -> LogbookChange
    {
        let before = snapshot()
        do {
            try changeOwnMappings(edits)
        } catch {
            try? apply(LogbookChange(from: before, to: snapshot()).reversed)
            throw error
        }
        let old = AttributeMappingTable.inSettings(defaults)
        let new = edits.filter { $0.place == .allSessions }.reduce(old) { $0.setting($1.rows) }
        if new != old { new.keepInSettings(defaults) }
        let processing = DataProcessing.inSettings(defaults)
        let edited = edits.filter { $0.place == .allSessions }.reduce(processing) { $1.edited($0) }
        let fields = DataProcessing(calculatedFields: edited.calculatedFields)
        if fields != processing { fields.keepInSettings(defaults) }
        return LogbookChange(
            from: before, to: snapshot(), allSessions: old, becoming: new, fields: (old: processing, new: fields))
    }
}
