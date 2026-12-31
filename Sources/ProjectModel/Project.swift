import Foundation

public struct ProjectSettings: Hashable, Codable, Sendable {
    public var outputWidth: Int
    public var outputHeight: Int
    public var frameRate: Double
    /// Explicit project length in seconds; `nil` means "until the last video input ends".
    public var duration: Double?
    /// Zoom, pan and crop applied to every video input (M15).
    public var framing: CameraFraming
    /// Opacity of the whole overlay layer (every object except videos), on top of each object's
    /// own opacity: one knob for a more see-through dashboard.
    public var overlayOpacity: Double
    /// Speed unit for every object in this project that has not pinned its own (#75). `automatic`
    /// follows the app-wide preference, which in turn follows the data.
    public var speedUnit: SpeedUnitSetting
    /// This project's attribute mapping (#111, #89): where each attribute comes from, what its
    /// numbers are in and what objects show it in. Deviations from the global mapping in
    /// preferences; a single input can deviate again.
    public var attributeMappings: AttributeMappingTable
    /// The font for every object in this project that has not chosen its own (#118). `nil` leaves
    /// each object in its built-in fonts, which is what a project saved before fonts could be
    /// chosen always did.
    public var typeface: Typeface?
    /// *Automatic* means what it meant before schema 3 (#464): a speed object shows the unit its
    /// file recorded even when that is metres per second, and coaching notes are in km/h and
    /// metres unless the app is set to mph. Set by `Project.migrateIfNeeded()` on a project saved
    /// by an earlier build, so opening it changes nothing; `false` for every project made since,
    /// where the region's road unit stands in instead.
    public var legacyAutomaticUnits: Bool
    /// Speed is labelled `kph` where it is drawn — a gauge's unit, a Stat Card's top speed, a map's
    /// legend — as it was before #792. Set by `Project.migrateIfNeeded()` on a project saved by an
    /// earlier build; `false` for every project made since, which spells it `km/h` as every
    /// screen of the app does.
    public var legacyKphLabel: Bool
    /// Coaching drawn into the video — a Corner Callout's notes, a script's `data.reference` —
    /// names the session's best lap *your best lap*, as it did before #792. Set by
    /// `Project.migrateIfNeeded()` on a project saved by an earlier build; `false` for every
    /// project made since, which says *your session best*, so it cannot be read as the day's.
    public var legacyBestLapPhrase: Bool

    public init(
        outputWidth: Int = 1920, outputHeight: Int = 1080, frameRate: Double = 30, duration: Double? = nil,
        framing: CameraFraming = .none, overlayOpacity: Double = 1, speedUnit: SpeedUnitSetting = .automatic,
        attributeMappings: AttributeMappingTable = AttributeMappingTable(), typeface: Typeface? = nil,
        legacyAutomaticUnits: Bool = false, legacyKphLabel: Bool = false, legacyBestLapPhrase: Bool = false
    ) {
        self.outputWidth = outputWidth
        self.outputHeight = outputHeight
        self.frameRate = frameRate
        self.duration = duration
        self.framing = framing
        self.overlayOpacity = overlayOpacity
        self.speedUnit = speedUnit
        self.attributeMappings = attributeMappings
        self.typeface = typeface
        self.legacyAutomaticUnits = legacyAutomaticUnits
        self.legacyKphLabel = legacyKphLabel
        self.legacyBestLapPhrase = legacyBestLapPhrase
    }

    private enum CodingKeys: String, CodingKey {
        case outputWidth, outputHeight, frameRate, duration, framing, overlayOpacity, speedUnit
        case attributeMappings, typeface, legacyAutomaticUnits, legacyKphLabel, legacyBestLapPhrase
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ProjectSettings()
        outputWidth = try c.decodeIfPresent(Int.self, forKey: .outputWidth) ?? d.outputWidth
        outputHeight = try c.decodeIfPresent(Int.self, forKey: .outputHeight) ?? d.outputHeight
        frameRate = try c.decodeIfPresent(Double.self, forKey: .frameRate) ?? d.frameRate
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        framing = try c.decodeIfPresent(CameraFraming.self, forKey: .framing) ?? .none
        overlayOpacity = try c.decodeIfPresent(Double.self, forKey: .overlayOpacity) ?? 1
        // A project saved before the chain existed had every object asserting its own unit, so
        // there was nothing for a project level to mean. `automatic` is therefore both the new
        // default and the right reading of an absent key: it changes nothing, because every object
        // in such a file pins its own unit anyway.
        speedUnit = try c.decodeIfPresent(SpeedUnitSetting.self, forKey: .speedUnit) ?? .automatic
        // Absent before the attribute table existed. An empty table is automatic on every field,
        // and automatic on every field is precisely what such a project already did.
        attributeMappings =
            try c.decodeIfPresent(AttributeMappingTable.self, forKey: .attributeMappings) ?? AttributeMappingTable()
        // Absent before fonts could be chosen, and absent means the built-in fonts it always drew.
        typeface = try c.decodeIfPresent(Typeface.self, forKey: .typeface)
        // Absent before schema 3. This decoder cannot see the schema, so it does not decide: the
        // migration sets it for a project saved by an earlier build.
        legacyAutomaticUnits = try c.decodeIfPresent(Bool.self, forKey: .legacyAutomaticUnits) ?? false
        // Absent before schema 11, and decided by the migration for the same reason.
        legacyKphLabel = try c.decodeIfPresent(Bool.self, forKey: .legacyKphLabel) ?? false
        legacyBestLapPhrase = try c.decodeIfPresent(Bool.self, forKey: .legacyBestLapPhrase) ?? false
    }

    /// The same settings with the framing removed (framing is applied by the compositor, so it
    /// never needs the media composition rebuilt).
    public var withoutFraming: ProjectSettings {
        var copy = self
        copy.framing = .none
        copy.overlayOpacity = 1
        return copy
    }
}

/// The document model. Pure data; saved as `project.json` inside a `.onboardproj` package.
public struct Project: Hashable, Codable, Sendable {
    public static let currentSchemaVersion = 26

    public var schemaVersion: Int
    public var settings: ProjectSettings
    public var inputs: [Input]
    /// Bottom-to-top draw order, as they are before the first timeline segment.
    public var displayObjects: [DisplayObject]
    public var export: ExportSettings
    /// Time-based changes to object visibility, position and opacity (camera switches, layouts).
    public var timeline: Timeline
    /// Named points and ranges worth coming back to. Unordered here; use `markersInProjectTime()`.
    public var markers: [Marker]
    /// What this project is of — track, car, driver, day — for text to show (#74). Not part of a
    /// template: a template is a layout, and these belong to one session.
    public var details: ProjectDetails
    /// Two laps side by side, the second kept level with the first by distance (#154); `nil` when
    /// the project is not comparing laps.
    public var lapComparison: LapComparisonSettings?
    /// What the video compares its laps with (#321, #937), and which lap a debrief and the corner clips are of; `nil`
    /// until one is chosen, and then the session's best. The Coaching window reads the same while a video is in front.
    public var coaching: CoachingSettings?
    /// What to try next session (#330), in a project saved before a plan was the circuit's alone (#937). Read, and
    /// never written: a plan made since is on the circuit's track definition.
    public var plan: NextSessionPlan?
    /// The driver has said whether `plan` is to go to the circuit (`planQuestion(circuits:)`). A record, like `exported`.
    public var isPlanAnswered: Bool
    /// The sessions the driver has said of whose traffic marks the video has (`trafficQuestion(entry:)`). A record too.
    public var answeredTraffic: [UUID] = []
    /// Stretches that play slower or faster, and moments that hold (#442), in project time.
    public var retimes: [Retime]
    /// A video has been exported from the project (#793): Getting Started's last step stays done
    /// when it is opened again. A record of what happened to the project, not part of what it
    /// draws, so undo does not take it back (`keepingRecords(of:)`).
    public var exported: Bool
    /// What the project is called until it is saved, when it was made from a Logbook session: the
    /// session as the Logbook lists it, with the time it began (#481, #759). Kept in the document
    /// so a project brought back after the app ended has the title it had (#845). A record, like
    /// `exported`: undo keeps it, and it changes no render.
    public var draftName: String?

    public init(
        schemaVersion: Int = Project.currentSchemaVersion,
        settings: ProjectSettings = ProjectSettings(),
        inputs: [Input] = [],
        displayObjects: [DisplayObject] = [],
        export: ExportSettings = .hd1080,
        timeline: Timeline = .empty,
        markers: [Marker] = [],
        details: ProjectDetails = ProjectDetails(),
        lapComparison: LapComparisonSettings? = nil,
        coaching: CoachingSettings? = nil,
        plan: NextSessionPlan? = nil,
        isPlanAnswered: Bool = false,
        retimes: [Retime] = [],
        exported: Bool = false,
        draftName: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.settings = settings
        self.inputs = inputs
        self.displayObjects = displayObjects
        self.export = export
        self.timeline = timeline
        self.markers = markers
        self.details = details
        self.lapComparison = lapComparison
        self.coaching = coaching
        self.plan = plan
        self.isPlanAnswered = isPlanAnswered
        self.retimes = retimes
        self.exported = exported
        self.draftName = draftName
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, settings, inputs, displayObjects, export, timeline, markers, details, lapComparison
        case coaching, plan, isPlanAnswered, answeredTraffic, retimes, exported, draftName
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        settings = try c.decodeIfPresent(ProjectSettings.self, forKey: .settings) ?? ProjectSettings()
        inputs = try c.decodeIfPresent([Input].self, forKey: .inputs) ?? []
        displayObjects = try c.decodeIfPresent([DisplayObject].self, forKey: .displayObjects) ?? []
        export = try c.decodeIfPresent(ExportSettings.self, forKey: .export) ?? .hd1080
        timeline = try c.decodeIfPresent(Timeline.self, forKey: .timeline) ?? .empty
        // Absent in projects saved before markers existed; an empty list is the right reading.
        markers = try c.decodeIfPresent([Marker].self, forKey: .markers) ?? []
        // Absent before details existed. None is the right reading, and it changes no render:
        // `ProjectDetails.fill` leaves a key with no value exactly as it was typed.
        details = try c.decodeIfPresent(ProjectDetails.self, forKey: .details) ?? ProjectDetails()
        // Absent before laps could be compared, and absent means not comparing: no render changes.
        lapComparison = try c.decodeIfPresent(LapComparisonSettings.self, forKey: .lapComparison)
        // Absent before the Coaching window existed; it changes no render either way.
        coaching = try c.decodeIfPresent(CoachingSettings.self, forKey: .coaching)
        // Absent before plans existed; a plan changes no render.
        plan = try c.decodeIfPresent(NextSessionPlan.self, forKey: .plan)
        // Absent before it was asked (#937), and in a project saved then nobody has answered. It changes no render.
        isPlanAnswered = try c.decodeIfPresent(Bool.self, forKey: .isPlanAnswered) ?? false
        answeredTraffic = try c.decodeIfPresent([UUID].self, forKey: .answeredTraffic) ?? []
        // Absent before retimes existed, and absent means none: output time is project time, so
        // no render changes.
        retimes = try c.decodeIfPresent([Retime].self, forKey: .retimes) ?? []
        // Absent before the export was remembered (#793): such a project says Export is still to
        // do, as it did when it was opened then. It changes no render.
        exported = try c.decodeIfPresent(Bool.self, forKey: .exported) ?? false
        // Absent before it was kept (#845), and in every project not made from a session: the
        // project is called by its Details, as it was. It changes no render.
        draftName = try c.decodeIfPresent(String.self, forKey: .draftName)
    }

    /// The objects as they appear at project `time`, with timeline overrides applied.
    public func displayObjects(at time: Double) -> [DisplayObject] {
        timeline.resolve(displayObjects, at: time)
    }

    /// Video objects in draw order.
    public var videoObjects: [DisplayObject] {
        displayObjects.filter { if case .video = $0.kind { return true } else { return false } }
    }

    public func input(_ id: InputID) -> Input? { inputs.first { $0.id == id } }
    public func displayObject(_ id: DisplayObjectID) -> DisplayObject? { displayObjects.first { $0.id == id } }

    public var videoInputs: [Input] { inputs.filter(\.kind.isVideo) }
    public var dataInputs: [Input] { inputs.filter(\.kind.isData) }

    /// Whether the checklist's *Line the data up with the video* is done: a data file has been
    /// placed against a video. A project with no video has nothing to line it up with, and the
    /// step is not ticked for it (#845).
    public var isDataLinedUpWithVideo: Bool {
        // Another logger lined up with its session's own file (#936) says nothing of the video.
        !videoInputs.isEmpty && dataInputs.contains { $0.sync != .identity && !takesLineUpFromLogbook($0.id) }
    }

    /// The camera that filmed a data input: the video it shares a clock with — embedded telemetry
    /// and a sidecar log follow their video — else the first clip lined up with its session in the
    /// Logbook (#930), else the video in the same place in the list.
    public func camera(for dataInputID: InputID) -> InputID? {
        let videos = videoInputs
        // Another logger lined up with its session's own file has that one's camera (#936).
        if takesLineUpFromLogbook(dataInputID), let own = ownFile(besideLogger: dataInputID) {
            return camera(for: own.id)
        }
        guard let data = input(dataInputID), !videos.isEmpty else { return nil }
        if let shared = videos.first(where: { $0.sync == data.sync }) { return shared.id }
        if let session = data.dataSettings.flatMap({ $0.logbookEntryID ?? $0.joinedLogbookEntryID }),
            let clip = clips(following: session).first
        {
            return clip.id
        }
        let index = dataInputs.firstIndex { $0.id == dataInputID } ?? 0
        return videos[min(index, videos.count - 1)].id
    }

    // MARK: - Serialisation

    public static func decode(_ data: Data) throws -> Project {
        let decoder = JSONDecoder()
        var project = try decoder.decode(Project.self, from: data)
        try project.migrateIfNeeded()
        return project
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Upgrades older schema versions in place. Throws for versions newer than this build knows.
    public mutating func migrateIfNeeded() throws {
        guard schemaVersion != Self.currentSchemaVersion else { return }
        guard schemaVersion < Self.currentSchemaVersion else {
            throw ProjectError.unsupportedSchemaVersion(schemaVersion)
        }
        // Steps one version at a time; each pins what the build before it did.
        migrateToSchema6()
        migrateFromSchema6()
        migrateFromSchema13()
        schemaVersion = Self.currentSchemaVersion
    }

    /// Schemas 1 to 5, a step at a time.
    private mutating func migrateToSchema6() {
        if schemaVersion < 2 {
            // 1 → 2 (#156): graphs drew the current moment at the right edge, with no line.
            for index in displayObjects.indices { displayObjects[index].kind.pinGraphPlayheadToTheRightEdge() }
            schemaVersion = 2
        }
        if schemaVersion < 3 {
            // 2 → 3 (#464): Automatic took the file's own speed unit, metres per second included,
            // and coaching notes were metric unless the app said mph.
            settings.legacyAutomaticUnits = true
            schemaVersion = 3
        }
        if schemaVersion < 4 {
            // 3 → 4 (#477): a RaceChrono archive's first lap ran from the start of the log, and a
            // lap column that was blank until the first crossing gave an incomplete first lap.
            onEveryDataInput { $0.legacyFirstLap = true }
            schemaVersion = 4
        }
        if schemaVersion < 5 {
            // 4 → 5 (#585): every corner the reference lap found was a corner, a kink only that lap
            // found among them, on the map, in corner-aware sectors and in the coaching.
            onEveryDataInput { $0.legacyCornersPerLap = true }
            schemaVersion = 5
        }
        if schemaVersion < 6 {
            // 5 → 6 (#598): the session's laps only took corners away from the reference lap; a
            // corner most laps found and the reference lap drove through was not one.
            onEveryDataInput { $0.legacyCornersOnlyDropped = true }
            schemaVersion = 6
        }
    }

    /// Schema 6 onwards, a step at a time.
    private mutating func migrateFromSchema6() {
        if schemaVersion < 7 {
            // 6 → 7 (#555): coaching gave distances to the metre whatever the GPS, and read brake
            // points through a dropout.
            onEveryDataInput { $0.legacyExactDistances = true }
            schemaVersion = 7
        }
        if schemaVersion < 8 {
            // 7 → 8 (#558): coaching said nothing of grip, and Corner Callouts draw its notes.
            onEveryDataInput { $0.legacyNoGripNotes = true }
            schemaVersion = 8
        }
        if schemaVersion < 9 {
            // 8 → 9 (#699): a speed dial's and bar's scale had no unit, and its numbers stood in
            // whatever unit was drawn — 0–140 was 0–140 in km/h too.
            drawSpeedScalesAsWritten()
            schemaVersion = 9
        }
        if schemaVersion < 10 {
            // 9 → 10 (#780): speed showed every reading, those where the GPS had no proper fix or a
            // position jumped included, and a Stat Card's top speed was the highest of them.
            onEveryDataInput { $0.legacyUnsoundSpeedShown = true }
            schemaVersion = 10
        }
        if schemaVersion < 11 {
            // 10 → 11 (#792): speed was labelled kph in the picture, coaching in the video called the
            // session's best lap "your best lap", and a timer's BEST line was the best lap so far.
            settings.legacyKphLabel = true
            settings.legacyBestLapPhrase = true
            for index in displayObjects.indices { displayObjects[index].kind.pinTimerBestToSoFar() }
            schemaVersion = 11
        }
        if schemaVersion < 12 {
            // 11 → 12 (#818): coaching's gap was the delta where the reference lap ended, and grip
            // and braking were read from the mapped G whether or not it followed the car. The
            // debrief's title card and Corner Callouts draw both.
            onEveryDataInput {
                $0.legacyGapAtReferenceEnd = true
                $0.legacyMappedGUnchecked = true
            }
            schemaVersion = 12
        }
        if schemaVersion < 13 {
            // 12 → 13 (#819): a track map drew each corner's number centred on its apex, on the
            // line and, where two corners are close, on each other.
            for index in displayObjects.indices { displayObjects[index].kind.pinCornerLabelsOnApex() }
            schemaVersion = 13
        }
    }

    /// Schema 13 onwards, a step at a time.
    private mutating func migrateFromSchema13() {
        if schemaVersion < 14 {
            // 13 → 14 (#828): the Grip Used attribute read every recorded G sample, laps whose G did
            // not follow the car included, and an object bound to it drew those.
            onEveryDataInput { $0.legacyGripUsedUnchecked = true }
            schemaVersion = 14
        }
        if schemaVersion < 15 {
            // 14 → 15 (#830): a Corner Callout's grip notes, read without a car's limit, took lateral
            // G the way the logger counted a turn, so a lap set against a lap of another session
            // whose logger counted the other way was read mirrored, and the callout draws that.
            onEveryDataInput { $0.legacyGripTurnsAsRecorded = true }
            schemaVersion = 15
        }
        if schemaVersion < 16 {
            // 15 → 16 (#862): a track map placed corner numbers in turn order, so a number whose
            // neighbour took the place by its bend could stand across another stretch of the line.
            for index in displayObjects.indices { displayObjects[index].kind.pinCornerLabelsInTurnOrder() }
            schemaVersion = 16
        }
        if schemaVersion < 17 {
            // 16 → 17 (#921): a RaceChrono archive's vehicle channels were all read under the
            // logger's numbers, so a mapping or an object named `canbus_10024`, and an attribute
            // nobody had mapped had no data.
            onEveryDataInput { $0.legacyNumberedChannels = true }
            schemaVersion = 17
        }
        if schemaVersion < 18 {
            // 17 → 18 (#918): a track map was a line, and a project had no copy of the circuit's edges.
            for index in displayObjects.indices { displayObjects[index].kind.pinTrackMapWithoutRoad() }
            onEveryDataInput { $0.trackEdges = nil }
            schemaVersion = 18
        }
        if schemaVersion < 19 {
            // 18 → 19 (#930): every clip and data file had a sync of the project's own, whatever the
            // Logbook said of the same clip.
            for index in inputs.indices { inputs[index].logbookClip = nil }
            schemaVersion = 19
        }
        if schemaVersion < 20 {
            // 19 → 20 (#933): every data file was read through its own mapping, the video's and the one in
            // Settings, whatever the Logbook had for its session or its car.
            onEveryDataInput { $0.logbookMapping = nil }
            schemaVersion = 20
        }
        if schemaVersion < 21 {
            // 20 → 21 (#1002): a RaceChrono archive of a session that was stopped and resumed was read
            // as its first recording alone, and the later laps were listed with nothing in them.
            onEveryDataInput { $0.legacyFirstRecordingOnly = true }
            schemaVersion = 21
        }
        migrateFromSchema21()
    }

    /// Changes the settings of every data input, the way a migration step pins what its build did.
    mutating func onEveryDataInput(_ change: (inout DataInputSettings) -> Void) {
        for index in inputs.indices {
            guard case .data(var data) = inputs[index].kind else { continue }
            change(&data)
            inputs[index].kind = .data(data)
        }
    }
}

public enum ProjectError: Error, Equatable, CustomStringConvertible {
    case unsupportedSchemaVersion(Int)
    case notAProject(String)
    case missingInput(InputID)

    public var description: String {
        switch self {
        case .unsupportedSchemaVersion(let version):
            "This video was saved by a newer version of Onboard Studio (schema \(version))."
        case .notAProject(let path): "\(path) is not an Onboard Studio video."
        case .missingInput(let id): "The video uses an input that does not exist (\(id))."
        }
    }
}

/// Locates `project.json` for either a `.onboardproj` package directory or a bare JSON file, and
/// resolves relative media paths against the right base directory.
public struct ProjectLocation: Sendable, Equatable {
    public static let packageExtension = "onboardproj"
    /// The extension used before the app was renamed from OverlayGen. Still opened, never written.
    public static let legacyPackageExtension = "overlayproj"
    public static let fileName = "project.json"

    /// True for a path this app treats as a project package, under either the current or the
    /// pre-rename extension.
    public static func isPackageExtension(_ ext: String) -> Bool {
        ext == packageExtension || ext == legacyPackageExtension
    }

    public let jsonURL: URL
    /// Base for relative `MediaReference` paths.
    public let baseDirectory: URL

    public init(_ url: URL) {
        if Self.isPackageExtension(url.pathExtension) {
            let directory = URL(fileURLWithPath: url.path, isDirectory: true)
            jsonURL = directory.appending(path: Self.fileName)
            baseDirectory = directory
        } else {
            jsonURL = url
            baseDirectory = URL(fileURLWithPath: url.deletingLastPathComponent().path, isDirectory: true)
        }
    }

    public func load() throws -> Project {
        guard FileManager.default.fileExists(atPath: jsonURL.path) else { throw ProjectError.notAProject(jsonURL.path) }
        return try Project.decode(try Data(contentsOf: jsonURL))
    }

    public func save(_ project: Project) throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try project.encoded().write(to: jsonURL, options: .atomic)
    }

    public func resolve(_ reference: MediaReference) -> URL {
        reference.resolved(relativeTo: baseDirectory)
    }
}
