import Foundation
import TelemetryKit

/// What was worked out about a circuit once, kept so the next visit does not start from nothing:
/// the start/finish line, how the lap is split into sectors, and what to call the place.
///
/// No licence covers sector geometry — no open source publishes it and no logger format carries
/// it (`docs/tracks-and-sectors.md`) — so a definition the driver writes, keeps and passes on is
/// the only route to a shared library, and being contributor-owned it carries no licensing
/// problem at all.
public struct TrackDefinition: Hashable, Codable, Sendable, Identifiable {
    /// Wikidata circuit id (`Q112563`) when the venue is in the bundled list, `nil` when it is
    /// not — a club circuit, a car park, an airfield.
    public var circuitID: String?
    /// Which of the circuit's configurations this is (#549): "Club Course". `nil` for the circuit's
    /// unnamed configuration, which is every definition saved before configurations existed.
    public var configuration: String?
    /// What to call it. Seeded from the circuit list or from the file, and editable, because the
    /// driver's name for a place beats a database's.
    public var name: String
    /// Where it is, so a session with no track name can still be matched to it.
    public var latitude: Double
    public var longitude: Double
    public var startFinish: LapLineSpec?
    public var sectors: SectorSpec
    /// `true` where the driver chose three equal parts, which is also what `sectors` says of a circuit nobody has
    /// chosen any for; `nil` otherwise, and in every file saved before (#934).
    public internal(set) var sectorsChosen: Bool?  // swiftlint:disable:this discouraged_optional_boolean
    /// What the circuit calls its corners, in driving order from the start/finish.
    ///
    /// The reason a definition is worth sharing: no source publishes corner numbering, so one
    /// driver working out that Sonoma goes 3, 3a, 4, 4a saves everyone else doing it.
    public var cornerLabels: [String]
    /// The turn names pinned to their apexes (#548), which name the corners in place of
    /// `cornerLabels` when there are any. A definition saved before has none.
    public var turnNames: [TurnName]
    /// `turnNames` are the configuration's turns, set by hand in Name Turns… (#794): every session
    /// here is measured at them and at nothing else. `false` until a driver adds or moves a turn,
    /// and for every definition saved before; the corners are then found on the laps, as before.
    public var turnsSetByHand: Bool
    /// When it was last written. Two drivers swapping definitions need to know which is newer.
    public var modified: Date
    /// What the driver planned to try next time here (#330), kept so the next project at this
    /// circuit opens knowing it.
    public var plan: NextSessionPlan?
    /// Who made a definition that ships with the app, and under what licence (#584): "LapViz
    /// (Mengal SRL), MIT". `nil` for the driver's own and for every file saved before.
    public var credit: String?
    /// Where the tarmac of this configuration ends, left and right (#918). `nil` for a circuit nobody
    /// has measured, for every file saved before, and for a file whose edges are damaged.
    public var edges: TrackEdges?

    public init(
        circuitID: String? = nil,
        configuration: String? = nil,
        name: String,
        latitude: Double,
        longitude: Double,
        startFinish: LapLineSpec? = nil,
        sectors: SectorSpec = SectorSpec(),
        cornerLabels: [String] = [],
        turnNames: [TurnName] = [],
        turnsSetByHand: Bool = false,
        modified: Date = Date(),
        plan: NextSessionPlan? = nil,
        edges: TrackEdges? = nil
    ) {
        self.circuitID = circuitID
        self.configuration = configuration.map(CircuitKey.cleaned).flatMap { $0.isEmpty ? nil : $0 }
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.startFinish = startFinish
        self.sectors = sectors
        self.cornerLabels = cornerLabels
        self.turnNames = turnNames
        self.turnsSetByHand = turnsSetByHand
        self.modified = modified
        self.plan = plan
        self.edges = edges
    }

    /// The key of the turns this configuration names its corners by (#907).
    public var turnsKey: String {
        TurnsKey.of(cornerLabels: cornerLabels, turnNames: turnNames, turnsSetByHand: turnsSetByHand)
    }

    /// What the definition is filed under: the Wikidata id where there is one, otherwise a slug
    /// of the name. The id is preferred because circuits get renamed by sponsors — Laguna Seca
    /// twice — and a definition should survive that.
    ///
    /// A configuration is filed beside its circuit (`CircuitKey`), so the unnamed configuration —
    /// every definition saved before #549 — keeps the file it always had.
    /// "Sonoma Raceway — Club Course" (#549).
    public var title: String { CircuitKey.title(name, configuration: configuration) }

    public var id: String { CircuitKey.make(circuitID ?? Self.slug(name), configuration: configuration) }

    /// Whether somebody chose the circuit's sectors: a session goes by the gates of its own file until then.
    public var hasChosenSectors: Bool { sectorsChosen == true || sectors.cut != SectorSpec() }

    /// Has the circuit split into `sectors`, which were chosen for it, or into none (`nil`).
    mutating func choose(_ sectors: SectorSpec?) {
        self.sectors = sectors ?? SectorSpec()
        sectorsChosen = sectors?.cut == SectorSpec() ? true : nil
    }

    /// Whether the definition says anything about the circuit's shape: a start/finish line,
    /// sectors or corner names. One that only keeps a plan — made from the Logbook, or from a file
    /// that brought its own laps — says nothing, and a new file at the circuit is set up as if
    /// there were no definition: its start/finish is suggested from the trace (#458).
    ///
    /// Edges alone do not count either (#918). None of what is applied to a file comes from them, so a
    /// circuit with edges and no line would have its new files left with no line suggested.
    public var hasGeometry: Bool {
        startFinish != nil || sectors != SectorSpec() || sectorsChosen == true || !cornerLabels.isEmpty
            || !turnNames.isEmpty
    }

    /// Whether the circuit's turns are called anything.
    public var hasTurns: Bool { !cornerLabels.isEmpty || !turnNames.isEmpty }

    public func hasSameTurns(as other: TrackDefinition) -> Bool {
        turnNames == other.turnNames && cornerLabels == other.cornerLabels && turnsSetByHand == other.turnsSetByHand
    }

    /// Whether there is anything in it for another driver: the plan is the driver's own.
    public var isWorthSharing: Bool { hasGeometry || edges?.mayBeHandedOn == true }

    /// What of it a new file is given, said once it is (#934): "start/finish and sectors", or for a circuit kept with no
    /// line, "sectors", "turn names" or both.
    public var setupWords: String {
        if startFinish != nil { return "start/finish and sectors" }
        guard sectors.cut != SectorSpec() else { return hasTurns ? "turn names" : "sectors" }
        return hasTurns ? "sectors and turn names" : "sectors"
    }

    /// Lowercased, accents folded, and runs of anything else collapsed to a single `-`, so the
    /// key is a safe file name and the same name always produces the same one.
    public static func slug(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var result = ""
        var pendingSeparator = false
        for character in folded {
            if character.isLetter || character.isNumber {
                if pendingSeparator, !result.isEmpty { result.append("-") }
                pendingSeparator = false
                result.append(character)
            } else {
                pendingSeparator = true
            }
        }
        return result.isEmpty ? "track" : String(result.prefix(64))
    }

    private enum CodingKeys: String, CodingKey {
        case circuitID, configuration, name, latitude, longitude, startFinish, sectors, sectorsChosen, cornerLabels,
            turnNames, turnsSetByHand, modified, plan, credit, edges
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        circuitID = try c.decodeIfPresent(String.self, forKey: .circuitID)
        configuration = try c.decodeIfPresent(String.self, forKey: .configuration)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Track"
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
        startFinish = try c.decodeIfPresent(LapLineSpec.self, forKey: .startFinish)
        sectors = try c.decodeIfPresent(SectorSpec.self, forKey: .sectors) ?? SectorSpec()
        sectorsChosen = try c.decodeIfPresent(Bool.self, forKey: .sectorsChosen)
        cornerLabels = try c.decodeIfPresent([String].self, forKey: .cornerLabels) ?? []
        turnNames = try c.decodeIfPresent([TurnName].self, forKey: .turnNames) ?? []
        // Absent before #794, when every list of turns only named the corners a lap found.
        turnsSetByHand = try c.decodeIfPresent(Bool.self, forKey: .turnsSetByHand) ?? false
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date(timeIntervalSince1970: 0)
        plan = try c.decodeIfPresent(NextSessionPlan.self, forKey: .plan)
        credit = try c.decodeIfPresent(String.self, forKey: .credit)
        // Damaged edges are no edges; the rest of the file is still worth having.
        edges = try? c.decodeIfPresent(TrackEdges.self, forKey: .edges)
    }
}

/// Track definitions on disk, one JSON file each.
///
/// Deliberately a directory of separate files rather than one database: a definition is meant to
/// be handed to another driver, and a file you can attach to a message is the whole point.
///
/// Behind the driver's own folder there can be a second, read-only one: the definitions that ship
/// with the app (#584), contributed by drivers who know those circuits. The driver's own always
/// wins. Whatever is written goes into the driver's folder. A name or a saved line starts from the
/// shipped definition when that is all there was and is the driver's own from then on; a plan or the
/// track's edges are kept by themselves and laid over it, so the shipped one can still be corrected
/// (`TrackLibrary+Overlay.swift`). Removing a definition removes only the driver's file, so the
/// shipped one shows through again.
public struct TrackLibrary: Sendable {
    public static let fileExtension = "onboardtrack"

    public let directory: URL
    /// The definitions that ship with the app, read-only; `nil` for none.
    public let builtIn: URL?

    /// Defaults to `~/Library/Application Support/OnboardStudio/Tracks`. Tests pass their own.
    /// `builtIn` is none unless asked for: the app asks for `TrackLibrary.bundled`.
    public init(directory: URL? = nil, builtIn: URL? = nil) {
        self.directory =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "OnboardStudio/Tracks")
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "OnboardStudio/Tracks")
        self.builtIn = builtIn
    }

    /// The folder of definitions that ship with the app (#584).
    public static var bundled: URL? { Bundle.module.url(forResource: "Tracks", withExtension: nil) }

    public func url(for id: String) -> URL {
        directory.appending(path: "\(TrackDefinition.slug(id)).\(Self.fileExtension)")
    }

    /// The definition filed under `id`, the driver's own before the app's, or `nil`. Never throws:
    /// a library that cannot be read is a library with nothing in it, not a reason to fail opening
    /// a project.
    public func definition(id: String) -> TrackDefinition? {
        let shipped = builtInDefinition(id: id)
        return (try? Self.read(from: url(for: id))).map { Self.composed($0, over: shipped) } ?? shipped
    }

    /// The same, but throwing where the driver has a file under `id` that cannot be read, for one who would take
    /// that for a circuit with nothing kept (#934).
    public func definitionIfReadable(id: String) throws -> TrackDefinition? {
        let shipped = builtInDefinition(id: id)
        guard FileManager.default.fileExists(atPath: url(for: id).path) else { return shipped }
        return Self.composed(try Self.read(from: url(for: id)), over: shipped)
    }

    /// Where the definition filed under `id` comes from.
    public enum Source: Sendable, Equatable {
        /// The driver's own: saved, imported or changed here.
        case yours
        /// One that ships with the app, which the driver has not changed; they may have a plan or edges of
        /// their own over it.
        case builtIn
    }

    /// Whose the definition filed under `id` is; `nil` when there is none.
    public func source(of id: String) -> Source? {
        let isShipped = shipsDefinition(id: id)
        if let stored = try? Self.read(from: url(for: id)), stored.hasGeometry || !isShipped { return .yours }
        return isShipped ? .builtIn : nil
    }

    /// Every definition, the driver's own and the app's that the driver has not replaced, newest
    /// first. Unreadable files are skipped.
    public func all() -> [TrackDefinition] {
        let shipped = Dictionary(
            (builtIn.map(Self.definitions(in:)) ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let yours = Self.definitions(in: directory).map { Self.composed($0, over: shipped[$0.id]) }
        let ids = Set(yours.map(\.id))
        return (yours + shipped.values.filter { !ids.contains($0.id) })
            .sorted { ($0.modified, $1.id) > ($1.modified, $0.id) }
    }

    /// Whether a definition filed under `id` ships with the app, whether or not the driver has one.
    public func shipsDefinition(id: String) -> Bool { builtInDefinition(id: id) != nil }

    /// The definition filed under `id` as it ships with the app, whatever the driver has.
    public func builtInDefinition(id: String) -> TrackDefinition? {
        guard let builtIn else { return nil }
        return try? Self.read(
            from: builtIn.appending(path: "\(TrackDefinition.slug(id)).\(Self.fileExtension)"))
    }

    private static func definitions(in folder: URL) -> [TrackDefinition] {
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return contents.filter { $0.pathExtension == fileExtension }.compactMap { try? read(from: $0) }
    }

    /// Keeps `plan` on the definition saved as `id`, or on `fresh()` when there is none — a circuit
    /// planned for the first time. A definition that has the plan already is not written again.
    public func remember(_ plan: NextSessionPlan, id: String, fresh: () -> TrackDefinition?) throws {
        try keep(under: id, fresh: fresh) { $0.plan = plan }
    }

    /// Every configuration kept for the circuit `circuitID` (#549), the unnamed one included.
    public func configurations(of circuitID: String) -> [TrackDefinition] {
        all().filter { $0.circuitID == circuitID }
    }

    /// Takes the plan off the circuit's definition (#460): its last experiment removed on the
    /// Logbook's circuit card. Whatever else is kept for the circuit stays.
    public func forgetPlan(id: String) throws {
        try keep(under: id) { $0.plan = nil }
    }

    /// Keeps `edges` on the definition filed under `id`, or on `fresh()` when there is none; `nil`
    /// takes them off it. Whatever else the definition holds stays. Edges that are not sound throw,
    /// and ones it has already are not written again.
    public func setEdges(_ edges: TrackEdges?, id: String, fresh: () -> TrackDefinition? = { nil }) throws {
        let sound = try edges.map { edges in
            guard let sound = edges.sanitised() else { throw CocoaError(.coderInvalidValue) }
            return sound
        }
        try keep(under: id, fresh: { sound == nil ? nil : fresh() }, { $0.edges = sound })
    }

    /// Puts the turns of the definition filed under `id` back to those of `earlier`, the definition as it was
    /// before they were named: the undo of Name Turns. Whatever else has been kept for the circuit since —
    /// its edges (#918), a plan — stays; with no `earlier`, a definition that was only its turns goes. One
    /// that is the shipped definition again is that, and no longer a copy of it.
    public func restoreTurns(of earlier: TrackDefinition?, id: String) throws {
        guard var definition = definition(id: id) ?? earlier else { return }
        definition.turnNames = earlier?.turnNames ?? []
        definition.turnsSetByHand = earlier?.turnsSetByHand ?? false
        definition.cornerLabels = earlier?.cornerLabels ?? []
        try putBack(definition, id: id, existed: earlier != nil)
    }

    // MARK: - A project's settings, and a file from someone else

    /// Saves the start/finish, sectors and turns a project has for a circuit. `setup` is made from
    /// the project, which knows nothing of the plan, the credit or the edges kept for the circuit,
    /// so those stay as they are.
    public func saveSetup(_ setup: TrackDefinition) throws {
        let kept = definition(id: setup.id)
        var definition = setup
        definition.plan = kept?.plan
        definition.credit = kept?.credit
        definition.edges = kept?.edges
        // What a project has says nothing of whether three equal parts were chosen; the circuit's file does.
        if setup.sectors.cut == SectorSpec() { definition.sectorsChosen = kept?.hasChosenSectors == true ? true : nil }
        try save(definition)
    }

    /// Saves a definition someone else made, in place of the one kept. It says nothing of what the
    /// driver planned here, so their own plan stays; and a file without edges, which every one made
    /// before they existed is, leaves the ones the driver has.
    public func saveImported(_ imported: TrackDefinition) throws {
        let kept = definition(id: imported.id)
        var definition = imported
        definition.plan = kept?.plan ?? imported.plan
        definition.edges = imported.edges ?? kept?.edges
        try save(definition)
    }

    /// `setup`, made from a project or kept for a circuit, as a file to hand to someone: with the edges kept for the
    /// circuit, and who the definition is owed to. The plan is the driver's own and stays here, and so do edges
    /// measured on a company's satellite picture (#942).
    public func forSharing(_ setup: TrackDefinition) -> TrackDefinition {
        let kept = definition(id: setup.id)
        var definition = setup
        definition.plan = nil
        definition.credit = kept?.credit
        definition.edges = kept?.edges.flatMap { $0.mayBeHandedOn ? $0 : nil }
        return definition
    }

    public func save(_ definition: TrackDefinition) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var stamped = definition
        stamped.modified = Date()
        try Self.write(stamped, to: url(for: definition.id))
        NotificationCenter.default.post(name: .trackDefinitionsChanged, object: definition.id)
    }

    /// Removes the driver's own definition filed under `id`; one that ships with the app, if any,
    /// is what `definition(id:)` gives from then on.
    public func remove(id: String) throws {
        let file = url(for: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
        NotificationCenter.default.post(name: .trackDefinitionsChanged, object: id)
    }

    // MARK: - The file itself

    public static func read(from url: URL) throws -> TrackDefinition { try read(Data(contentsOf: url)) }

    static func read(_ data: Data) throws -> TrackDefinition {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TrackDefinition.self, from: data)
    }

    public static func write(_ definition: TrackDefinition, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(definition).write(to: url, options: .atomic)
    }
}

extension DataInputSettings {
    /// Whether the circuit's `definition` has turns — names or a list set by hand — other than the
    /// ones this file was given (#794): a project saved before the driver set the circuit's turns,
    /// or before they renamed them, keeps its own until it is told to take the circuit's.
    public func turnsDiffer(from definition: TrackDefinition) -> Bool {
        guard !definition.turnNames.isEmpty || !definition.cornerLabels.isEmpty else { return false }
        return turnNames != definition.turnNames || turnsSetByHand != definition.turnsSetByHand
            || cornerLabels != definition.cornerLabels
    }

    /// The circuit's turns, as `definition` keeps them, in place of this file's.
    public mutating func takeTurns(of definition: TrackDefinition) {
        turnNames = definition.turnNames
        turnsSetByHand = definition.turnsSetByHand
        cornerLabels = definition.cornerLabels
    }

    /// Whether the project's copy of the circuit's edges (#918) is other than what the track library keeps
    /// for it, `definition`: measured again, put right by hand, taken away, or measured since the file was
    /// added. Only where they are counts, and not when or how they were found.
    public func edgesDiffer(from definition: TrackDefinition?) -> Bool {
        switch (trackEdges, definition?.edges) {
        case (nil, nil): false
        case (let mine?, let kept?): !mine.isSamePlaces(as: kept)
        default: true
        }
    }

    /// The edges `definition` keeps, or none, in place of this file's copy.
    public mutating func takeEdges(of definition: TrackDefinition?) {
        trackEdges = definition?.edges?.sanitised()
    }

    /// The edges a map draws a road between: none for a file timed in runs, whose course is laid out at the
    /// venue and is not the circuit. The copy stays, for a file that goes back to laps.
    public var roadEdges: TrackEdges? { timesRuns ? nil : trackEdges }

    /// Moves the file to the circuit `id`, or to none, with the edges of `definition`, what is kept for it.
    /// Choosing the circuit it is at already changes nothing: that the kept edges differ is offered. A copy
    /// taken by a file whose circuit was only `recognised` is that circuit's.
    public mutating func setCircuit(_ id: String?, recognised: String?, definition: TrackDefinition?) {
        let before = circuitID ?? (trackEdges == nil ? nil : recognised)
        circuitID = id
        if id != before { takeEdges(of: definition) }
    }

    /// Sets the file up as `definition` says, a file the driver chose to import. Edges it carries are the
    /// driver's to give. Without any the project's own copy stays, unless the import moves the file to
    /// another circuit or configuration: then they are `kept`'s, what the track library has for that one.
    /// `recognised` is the circuit the file is taken to be at when none is set.
    public mutating func takeImported(_ definition: TrackDefinition, kept: TrackDefinition?, recognised: String?) {
        let before = CircuitKey.make(circuitID ?? recognised ?? "", configuration: configuration)
        if let circuitID = definition.circuitID { self.circuitID = circuitID }
        if let line = definition.startFinish { lapLine = line }
        sectors = definition.sectors
        cornerLabels = definition.cornerLabels
        turnNames = definition.turnNames
        turnsSetByHand = definition.turnsSetByHand
        configuration = definition.configuration
        if definition.edges != nil {
            takeEdges(of: definition)
        } else if CircuitKey.make(circuitID ?? recognised ?? "", configuration: configuration) != before {
            takeEdges(of: kept)
        }
    }
}

extension Notification.Name {
    /// A track definition was saved or removed; the object is its id (#907). The Logbook reads
    /// again the grip of the sessions whose corners it named by the turns as they were.
    public static let trackDefinitionsChanged = Notification.Name("OnboardStudioTrackDefinitionsChanged")
}
