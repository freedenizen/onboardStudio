import Foundation
import TelemetryKit

/// A path to a media or data file. Relative paths resolve against the project's directory.
public struct MediaReference: Hashable, Codable, Sendable {
    public var path: String

    public init(path: String) { self.path = path }

    public func resolved(relativeTo base: URL?) -> URL {
        if path.hasPrefix("/") || base == nil { return URL(fileURLWithPath: path) }
        return URL(fileURLWithPath: path, relativeTo: base).standardizedFileURL
    }
}

/// One file of a clip sequence: where it comes from, which part of it plays, and how much
/// (black) gap precedes it.
public struct VideoClip: Hashable, Codable, Sendable {
    public var source: MediaReference
    /// Seconds inside this file; `nil` ends mean the whole file.
    public var trim: TrimRange
    /// Seconds of black before the clip starts (0 = back to back with the previous one).
    public var gapBefore: Double
    /// Playback speed of this clip alone (1 = as recorded; 2 = twice as fast), multiplied with
    /// the input's own play speed.
    public var speed: Double

    public init(source: MediaReference, trim: TrimRange = .none, gapBefore: Double = 0, speed: Double = 1) {
        self.source = source
        self.trim = trim
        self.gapBefore = gapBefore
        self.speed = speed
    }

    /// Seconds this clip occupies on the sequence axis when its file plays `played` seconds.
    public func sequenceDuration(played: Double) -> Double { max(0, played) / max(speed, 0.01) }

    private enum CodingKeys: String, CodingKey {
        case source, trim, gapBefore, speed
    }

    /// Accepts both the M15 form (`{ "path": … }`) and the full form.
    public init(from decoder: any Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self), c.contains(.source) {
            source = try c.decode(MediaReference.self, forKey: .source)
            trim = try c.decodeIfPresent(TrimRange.self, forKey: .trim) ?? .none
            gapBefore = try c.decodeIfPresent(Double.self, forKey: .gapBefore) ?? 0
            speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1
        } else {
            source = try MediaReference(from: decoder)
            trim = .none
            gapBefore = 0
            speed = 1
        }
    }
}

public struct VideoInputSettings: Hashable, Codable, Sendable {
    public var trim: TrimRange
    public var includeAudio: Bool
    /// Degrees, clockwise; any value, normally 0 / 90 / 180 / 270.
    public var rotation: Double
    public var mirror: Mirror
    public var crop: CropInsets
    public var color: ColorAdjustments
    public var chromaKey: ChromaKey?
    public var audio: AudioSettings
    /// Fisheye / 360° unwrap (M12); `.none` leaves the picture as recorded.
    public var lens: LensSettings
    /// Further files played back to back after `source` as one continuous video (camera
    /// chapters); trim, sync and picture settings apply to the whole sequence. Each clip can be
    /// trimmed on its own and preceded by a gap.
    public var clips: [VideoClip]
    /// Steadying the picture (#262). Absent in files saved before it, which is off: as recorded.
    public var stabilisation: StabilisationSettings
    /// The Logbook clip this is, when its line-up with its session is the Logbook's (#930); `nil` for one
    /// that keeps its own `sync`, as every clip did before schema 19.
    public var logbookClip: LogbookClipLink?

    public init(
        trim: TrimRange = .none,
        includeAudio: Bool = true,
        rotation: Double = 0,
        mirror: Mirror = .none,
        crop: CropInsets = .none,
        color: ColorAdjustments = .neutral,
        chromaKey: ChromaKey? = nil,
        audio: AudioSettings = .neutral,
        lens: LensSettings = .none,
        clips: [VideoClip] = [],
        stabilisation: StabilisationSettings = .off
    ) {
        self.trim = trim
        self.includeAudio = includeAudio
        self.rotation = rotation
        self.mirror = mirror
        self.crop = crop
        self.color = color
        self.chromaKey = chromaKey
        self.audio = audio
        self.lens = lens
        self.clips = clips
        self.stabilisation = stabilisation
    }

    // Older documents lack the picture/audio fields; decode them as neutral.
    private enum CodingKeys: String, CodingKey {
        case trim, includeAudio, rotation, mirror, crop, color, chromaKey, audio, lens, clips, stabilisation
        case logbookClip
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trim = try c.decodeIfPresent(TrimRange.self, forKey: .trim) ?? .none
        includeAudio = try c.decodeIfPresent(Bool.self, forKey: .includeAudio) ?? true
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
        mirror = try c.decodeIfPresent(Mirror.self, forKey: .mirror) ?? .none
        crop = try c.decodeIfPresent(CropInsets.self, forKey: .crop) ?? .none
        color = try c.decodeIfPresent(ColorAdjustments.self, forKey: .color) ?? .neutral
        chromaKey = try c.decodeIfPresent(ChromaKey.self, forKey: .chromaKey)
        audio = try c.decodeIfPresent(AudioSettings.self, forKey: .audio) ?? .neutral
        lens = try c.decodeIfPresent(LensSettings.self, forKey: .lens) ?? .none
        clips = try c.decodeIfPresent([VideoClip].self, forKey: .clips) ?? []
        stabilisation = try c.decodeIfPresent(StabilisationSettings.self, forKey: .stabilisation) ?? .off
        // Absent for a clip with a sync of its own. A damaged one is none: the clip plays where the file says.
        logbookClip = try? c.decodeIfPresent(LogbookClipLink.self, forKey: .logbookClip)
    }
}

public struct ImageInputSettings: Hashable, Codable, Sendable {
    public init() {}
}

/// Start/finish line for lap detection.
public struct LapLineSpec: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Direction of travel across the line in degrees, or `nil` for any direction.
    public var headingDegrees: Double?
    public var halfWidthMeters: Double
    public var headingToleranceDegrees: Double
    /// Warm-up crossings to skip before lap 1 starts.
    public var ignoreFirstCrossings: Int

    public init(
        latitude: Double,
        longitude: Double,
        headingDegrees: Double? = nil,
        halfWidthMeters: Double = 25,
        headingToleranceDegrees: Double = 60,
        ignoreFirstCrossings: Int = 0
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.headingDegrees = headingDegrees
        self.halfWidthMeters = halfWidthMeters
        self.headingToleranceDegrees = headingToleranceDegrees
        self.ignoreFirstCrossings = ignoreFirstCrossings
    }
}

extension Input {
    /// This input's data settings, or `nil` when it is not a data input.
    public var dataSettings: DataInputSettings? {
        if case .data(let settings) = kind { return settings }
        return nil
    }
}

public struct DataInputSettings: Hashable, Codable, Sendable {
    /// Importer id to force (e.g. `racechrono-csv`); `nil` auto-detects.
    public var importerID: String?
    /// Column name → channel role identifier (e.g. `"Coolant": "obd:Coolant"`, `"KPH": "speed"`).
    public var roleOverrides: [String: String]
    /// Column name → unit text (`km/h`, `mph`, `ft`, …) when the file's unit is missing or wrong.
    public var unitOverrides: [String: String]
    /// This input's deviations from the project's attribute mapping (#111) — the bottom level of
    /// the chain, for when one file is the exception. Attribute-keyed, where `roleOverrides` and
    /// `unitOverrides` above are column-keyed; both are applied, and this one wins.
    public var attributeMappings: AttributeMappingTable
    public var deriveSpeedFromPosition: Bool
    public var deriveHeadingFromPosition: Bool
    /// Resample linear channels to this rate (Hz); `nil` keeps the recorded rate.
    public var resampleHertz: Double?
    /// Moving-average window in seconds (0 = off).
    public var smoothingSeconds: Double
    public var calculatedFields: [CalculatedFieldSpec]
    /// The positions and the distance are left as recorded, and with them the lap times, whatever the two above
    /// say (#935): how the Logbook reads its sessions (`LogbookEntry.readingSettings(_:)`). Not kept in a
    /// document: a video with settings of its own resamples and smooths them with the rest, as it always has, and one
    /// that has them from the Logbook leaves them (`leavesPositionsAsRecorded`, which is what to ask).
    public var positionsAsRecorded = false
    /// When set, laps come from crossings of this line instead of the file's lap markers.
    public var lapLine: LapLineSpec?
    /// The finish of a point-to-point course (#552): with it, `lapLine` is the start and the file
    /// is timed in runs from one to the other — an autocross, a hill climb, a stage. `nil`, as in
    /// every project saved before runs existed, is a circuit timed in laps.
    public var runFinishLine: LapLineSpec?

    /// Whether the file is timed in runs: both a start and a finish line are set.
    public var timesRuns: Bool { lapLine != nil && runFinishLine != nil }
    // swiftlint:disable discouraged_optional_boolean
    /// Whether its standing starts and stops are measured (#553): 0–60, the quarter mile, 60–0.
    /// `nil`, as in every project saved before, is automatic: measured when the file has no laps
    /// and no runs. Nothing drew these numbers before, so measuring cannot change a saved render.
    public var measuresPerformance: Bool?
    // swiftlint:enable discouraged_optional_boolean
    /// How each lap is divided for sector times.
    public var sectors: SectorSpec
    /// The circuit this file was recorded at, as a Wikidata id (`Q112563`) or a track-definition
    /// key. Set when the file is added and correctable; `nil` means nothing has been decided.
    public var circuitID: String?
    /// What this circuit calls its corners, in driving order from the start/finish, one per
    /// corner the detector finds. Strings, because circuits number 3, 3a, 4, 4a. Empty leaves
    /// the map counting them instead.
    public var cornerLabels: [String]
    /// The circuit's turn names, each pinned to its apex (#548). Once any is set these are what
    /// names the corners and `cornerLabels` is not read; a project saved before has none, and
    /// keeps the names its list gave.
    public var turnNames: [TurnName]
    /// `turnNames` are the circuit's turns, set by hand (#794; `TrackDefinition.turnsSetByHand`),
    /// copied from the circuit with its names. `false` finds the corners on the laps, as every
    /// project saved before did.
    public var turnsSetByHand = false
    /// Where the circuit's tarmac ends (#918), copied from its definition as the turns are, so a Track Map
    /// draws the road the same on a Mac that has no track library. `nil` until a circuit with edges is
    /// given, and for every project saved before.
    public var trackEdges: TrackEdges?
    /// Which of the circuit's configurations the file drove (#549): "Club Course"; `nil` for the
    /// circuit's unnamed configuration, which is every file added before configurations existed.
    /// Which saved start/finish, sectors, turn names and plan belong to it.
    public var configuration: String?
    /// Seconds of the data file to keep, in its own time. Applied before laps are detected, so a
    /// trimmed-away out-lap is not counted and does not compete for the best lap.
    public var trim: TrimRange
    /// The logbook entry made from this file when it was added (#349); `nil` before the logbook
    /// existed, or when the preference was off. Bookkeeping only: it changes no render.
    public var logbookEntryID: UUID?
    /// The logbook session this file was kept on as another logger (#841): its entry lists the file among its
    /// `furtherFiles`, and the file is no session of its own. `nil` for every other file.
    public var joinedLogbookEntryID: UUID?
    /// The Logbook's attribute mapping for the session in `logbookEntryID`, when this input follows it
    /// (#933): the video's own copy of the whole chain in force there (`LogbookMappings.inForce(for:)`),
    /// and all it is read with. Empty follows a session with nothing mapped. `nil` is an input with the
    /// chain of its own that every input had before schema 20. Read it through
    /// `Project.mappingResolver(for:allSessions:)`.
    public var logbookMapping: AttributeMappingTable?
    /// The file was relinked to another than its session's (#933): `logbookMapping` stays all it is read with
    /// and is this video's now, which the Logbook's no longer replaces. It is about the mapping and nothing else:
    /// whatever else asks which session the file is goes by `logbookEntryID`, as for any relinked file. `false` for every file that was never relinked so.
    public var mappingDetached = false
    /// The file's laps are its session's in the Logbook (#934): `lapLine`, `runFinishLine`, `sectors`, the circuit,
    /// the turns and the edges above are the video's copy of what that session has, replaced when it changes
    /// (`Project.followLaps(_:)`), and other sessions' laps are read as the Logbook lists them. `false` is a file
    /// with a setup of its own, as every one had before schema 22.
    public var followsLogbookLaps = false
    /// How the file's data is worked on is its session's in the Logbook (#935): `deriveSpeedFromPosition`,
    /// `deriveHeadingFromPosition`, `resampleHertz`, `smoothingSeconds` and `calculatedFields` above are the video's
    /// copy of what is in force there, replaced when that changes (`Project.followProcessing(_:)`), and the positions
    /// are left as recorded, as the Logbook reads them (`leavesPositionsAsRecorded`). `false` is a file with settings
    /// of its own, which reach the positions too, as every one had before schema 23.
    public var followsLogbookProcessing = false
    /// The file was relinked to another than its session's (#935): it goes on being read with the copy, which the
    /// Logbook's settings no longer replace. As `mappingDetached` is for the mapping, and told apart from it, as a
    /// file can follow the one and not the other.
    public var processingDetached = false
    /// Nobody has said yet whether this file is to follow its session's processing (#935): the video is asked, once
    /// (`Project.processingQuestion`). Set by the migration of a project saved before schema 23; `false` for every input
    /// since, whose settings its driver chose, and for one that has been answered for. It changes no render.
    public var isProcessingUnanswered = false
    /// The file of a session's other logger lies beside the session's own as it does in the Logbook (#936); `false`, as
    /// before schema 24, where the video puts it.
    public var followsLogbookLineUp = false
    /// The copy of that line-up `Input.sync` is worked out from (`Project.seatLoggers()`); `nil` until there is one.
    public var logbookLineUp: LoggerLineUp?
    /// As `isProcessingUnanswered`, of whose line-up it is to have (`Project.lineUpQuestion`), before schema 24.
    public var isLineUpUnanswered = false
    /// The file's first lap is read as builds before schema 4 read it (#477): a RaceChrono
    /// archive's first lap runs from the start of the log, out-lap and all, and a lap column
    /// that is blank until the first crossing gives an incomplete first lap. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved by an earlier build, so its
    /// lap numbers, counts and deltas stay as they were; `false` for every input added since.
    public var legacyFirstLap: Bool
    /// Every corner the reference lap finds is numbered, as builds before schema 5 numbered them
    /// (#585), rather than only those most of the session's laps agree on. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved by an earlier build, so its
    /// map, corner-aware sectors and coaching keep their corners; `false` for every input since.
    public var legacyCornersPerLap = false
    /// The session's laps only take corners away from the reference lap, as schema-5 builds read
    /// them (#585), rather than also adding the corners most laps find that it does not (#598).
    /// Set by `Project.migrateIfNeeded()` on the inputs of a project saved at schema 5; `false`
    /// for every input since.
    public var legacyCornersOnlyDropped = false
    /// Coaching gives distances to the metre whatever the GPS, and reads brake points through a
    /// dropout, as builds before #555 did. Set by `Project.migrateIfNeeded()` on the inputs of a
    /// project saved at schema 6 or earlier; `false` for every input since.
    public var legacyExactDistances = false
    /// Coaching says nothing of grip, as builds before #558 did. Set by `Project.migrateIfNeeded()`
    /// on the inputs of a project saved at schema 7 or earlier; `false` for every input since.
    public var legacyNoGripNotes = false
    /// Objects show every speed reading, those where the GPS was unsound included, and a Stat
    /// Card's top speed is the highest of them, as builds before #780 did. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved at schema 9 or earlier;
    /// `false` for every input since.
    public var legacyUnsoundSpeedShown = false
    /// Coaching's gap between the two laps is the delta where the reference lap ends, rather than
    /// the difference of the two lap times printed beside it, as builds before #818 read it. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved at schema 11 or earlier;
    /// `false` for every input since.
    public var legacyGapAtReferenceEnd = false
    /// Coaching reads grip and braking from the mapped Lateral G and Longitudinal G whether or not
    /// they follow the car's motion from the GPS, as builds before #818 did. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved at schema 11 or earlier;
    /// `false` for every input since.
    public var legacyMappedGUnchecked = false
    /// The Grip Used attribute is read from every recorded Lateral G and Longitudinal G sample,
    /// laps whose G does not follow the car included, as builds before #828 drew it. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved at schema 13 or earlier;
    /// `false` for every input since.
    public var legacyGripUsedUnchecked = false
    /// A Corner Callout's grip notes, read without a car's limit against the two laps' own
    /// envelope, take each lap's lateral G the way its logger counted a turn, as builds before #830
    /// did, rather than right positive whatever the logger. Coaching read against the car's limit
    /// is right positive either way. Set by `Project.migrateIfNeeded()` on the inputs of a project
    /// saved at schema 14 or earlier; `false` for every input since.
    public var legacyGripTurnsAsRecorded = false
    /// A RaceChrono archive's vehicle channels are read under the logger's numbers — `canbus_10024`,
    /// `channel_10024` — as builds before #921 read them all, rather than under the name RaceChrono
    /// has for each (`rpm`), so the mappings and objects that name them keep doing so and nothing
    /// that had no data starts to draw. Set by `Project.migrateIfNeeded()` on the inputs of a
    /// project saved at schema 16 or earlier; `false` for every input since.
    public var legacyNumberedChannels = false
    /// A RaceChrono archive of a session that was stopped and resumed is read as its first
    /// recording alone, with the laps of the later ones listed and nothing recorded in them, as
    /// builds before #1002 read it, so the best lap, the lap count and the distance its objects
    /// show stay what they were. Set by `Project.migrateIfNeeded()` on the inputs of a project saved
    /// at schema 20 or earlier; `false` for every input since.
    public var legacyFirstRecordingOnly = false
    /// The lap being driven when a session was stopped is timed on through the paddock to the first
    /// crossing after the resume, as builds before #1004 read a RaceChrono CSV of a resumed session, so
    /// the best lap and the lap count its objects show stay what they were. An archive's laps keep the
    /// numbers its list gives them, even where that starts again after a stop. Set by
    /// `Project.migrateIfNeeded()` on the inputs of a project saved at schema 24 or earlier; `false`
    /// for every input since.
    public var legacyLapsAcrossStops = false
    /// The corners marked as traffic or a flag are those in the project's `coaching`, as before #937, not the session's.
    /// Set by `Project.migrateIfNeeded()` at schema 25 or earlier, and by `Project.followTraffic(_:)`.
    public var legacyOwnTraffic = false
    /// The copy of those marked on its session in the Logbook, which any other file is read with.
    public var sessionTraffic: [TrafficSpan] = []
    /// The longest stretch of unsound GPS, in seconds, whose speed is bridged from the sound
    /// readings either side (#780); a longer one shows no reading. Read only when
    /// `legacyUnsoundSpeedShown` is off.
    public var unsoundBridgeSeconds = DataInputSettings.defaultUnsoundBridgeSeconds
    /// The bridge a new data input gets: a few seconds, long enough to carry a speedometer through
    /// a brief loss of fix and short enough not to invent a corner's speeds.
    public static let defaultUnsoundBridgeSeconds = 3.0

    public init(
        importerID: String? = nil,
        roleOverrides: [String: String] = [:],
        unitOverrides: [String: String] = [:],
        attributeMappings: AttributeMappingTable = AttributeMappingTable(),
        deriveSpeedFromPosition: Bool = true,
        deriveHeadingFromPosition: Bool = true,
        resampleHertz: Double? = nil,
        smoothingSeconds: Double = 0,
        calculatedFields: [CalculatedFieldSpec] = [],
        lapLine: LapLineSpec? = nil,
        runFinishLine: LapLineSpec? = nil,
        sectors: SectorSpec = SectorSpec(),
        circuitID: String? = nil,
        cornerLabels: [String] = [],
        turnNames: [TurnName] = [],
        trim: TrimRange = .none,
        legacyFirstLap: Bool = false
    ) {
        self.legacyFirstLap = legacyFirstLap
        self.importerID = importerID
        self.roleOverrides = roleOverrides
        self.unitOverrides = unitOverrides
        self.attributeMappings = attributeMappings
        self.deriveSpeedFromPosition = deriveSpeedFromPosition
        self.deriveHeadingFromPosition = deriveHeadingFromPosition
        self.resampleHertz = resampleHertz
        self.smoothingSeconds = smoothingSeconds
        self.calculatedFields = calculatedFields
        self.lapLine = lapLine
        self.runFinishLine = runFinishLine
        self.sectors = sectors
        self.circuitID = circuitID
        self.cornerLabels = cornerLabels
        self.turnNames = turnNames
        self.trim = trim
    }

    private enum CodingKeys: String, CodingKey {
        case importerID, roleOverrides, unitOverrides, attributeMappings
        case deriveSpeedFromPosition, deriveHeadingFromPosition
        case resampleHertz, smoothingSeconds, calculatedFields, lapLine, runFinishLine, sectors, circuitID
        case cornerLabels, turnNames, turnsSetByHand, trackEdges, configuration, trim
        case logbookEntryID, joinedLogbookEntryID, logbookMapping, mappingDetached, followsLogbookLaps,
            followsLogbookProcessing, processingDetached, isProcessingUnanswered, followsLogbookLineUp, logbookLineUp,
            isLineUpUnanswered,
            legacyFirstLap, legacyCornersPerLap, legacyCornersOnlyDropped, legacyExactDistances,
            legacyNoGripNotes, legacyUnsoundSpeedShown, legacyGapAtReferenceEnd, legacyMappedGUnchecked,
            legacyGripUsedUnchecked, legacyGripTurnsAsRecorded, legacyNumberedChannels, legacyFirstRecordingOnly,
            legacyLapsAcrossStops, legacyOwnTraffic, sessionTraffic
        case measuresPerformance, unsoundBridgeSeconds
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        importerID = try c.decodeIfPresent(String.self, forKey: .importerID)
        roleOverrides = try c.decodeIfPresent([String: String].self, forKey: .roleOverrides) ?? [:]
        unitOverrides = try c.decodeIfPresent([String: String].self, forKey: .unitOverrides) ?? [:]
        // Absent before the attribute table existed. An empty table is automatic on every field,
        // which is exactly what such a project did: only `roleOverrides` and `unitOverrides` spoke.
        attributeMappings =
            try c.decodeIfPresent(AttributeMappingTable.self, forKey: .attributeMappings) ?? AttributeMappingTable()
        deriveSpeedFromPosition = try c.decodeIfPresent(Bool.self, forKey: .deriveSpeedFromPosition) ?? true
        deriveHeadingFromPosition = try c.decodeIfPresent(Bool.self, forKey: .deriveHeadingFromPosition) ?? true
        resampleHertz = try c.decodeIfPresent(Double.self, forKey: .resampleHertz)
        smoothingSeconds = try c.decodeIfPresent(Double.self, forKey: .smoothingSeconds) ?? 0
        calculatedFields = try c.decodeIfPresent([CalculatedFieldSpec].self, forKey: .calculatedFields) ?? []
        lapLine = try c.decodeIfPresent(LapLineSpec.self, forKey: .lapLine)
        // Absent before runs (#552): every such project was timed in laps, which nil keeps.
        runFinishLine = try c.decodeIfPresent(LapLineSpec.self, forKey: .runFinishLine)
        measuresPerformance = try c.decodeIfPresent(Bool.self, forKey: .measuresPerformance)
        // Absent in projects saved before sectors existed. Nothing drew a sector time then, so
        // measuring them now cannot change how such a project renders.
        sectors = try c.decodeIfPresent(SectorSpec.self, forKey: .sectors) ?? SectorSpec()
        // Absent before circuits were identified. Left nil rather than worked out on open: a
        // saved project keeps the lap line and sectors it was saved with, whatever the circuit
        // library has learned since.
        circuitID = try c.decodeIfPresent(String.self, forKey: .circuitID)
        cornerLabels = try c.decodeIfPresent([String].self, forKey: .cornerLabels) ?? []
        // Absent before names were pinned (#548): the list above names the corners, as it did.
        turnNames = try c.decodeIfPresent([TurnName].self, forKey: .turnNames) ?? []
        // Absent before #794. No project saved before had turns set by hand, so `false` is what it
        // always meant: the corners are found on the laps.
        turnsSetByHand = try c.decodeIfPresent(Bool.self, forKey: .turnsSetByHand) ?? false
        // Absent before schema 18, and for a circuit without. Damaged ones are none: the map draws its line.
        trackEdges = try? c.decodeIfPresent(TrackEdges.self, forKey: .trackEdges)
        configuration = try c.decodeIfPresent(String.self, forKey: .configuration)
        // Absent in projects saved before data could be trimmed; no trim is the right reading.
        trim = try c.decodeIfPresent(TrimRange.self, forKey: .trim) ?? .none
        logbookEntryID = try c.decodeIfPresent(UUID.self, forKey: .logbookEntryID)
        // Absent before #841: no file was kept on another session.
        joinedLogbookEntryID = try c.decodeIfPresent(UUID.self, forKey: .joinedLogbookEntryID)
        // Absent before schema 20. A damaged one fails the file, as `attributeMappings` does: read as absent
        // it would hand the input to this Mac's own mapping, and draw something else.
        logbookMapping = try c.decodeIfPresent(AttributeMappingTable.self, forKey: .logbookMapping)
        // Absent before a relinked file could keep its copy: one that has a copy follows, as it did.
        mappingDetached = try c.decodeIfPresent(Bool.self, forKey: .mappingDetached) ?? false
        // Absent before schemas 22 and 23, when none did; the migration says so on an older project.
        followsLogbookLaps = try c.decodeIfPresent(Bool.self, forKey: .followsLogbookLaps) ?? false
        followsLogbookProcessing = try c.decodeIfPresent(Bool.self, forKey: .followsLogbookProcessing) ?? false
        processingDetached = try c.decodeIfPresent(Bool.self, forKey: .processingDetached) ?? false
        // Absent in one of schema 23 or 24 from before its question: not asked. The migration sets them.
        isProcessingUnanswered = try c.decodeIfPresent(Bool.self, forKey: .isProcessingUnanswered) ?? false
        isLineUpUnanswered = try c.decodeIfPresent(Bool.self, forKey: .isLineUpUnanswered) ?? false
        // Absent before schema 24, whose migration sets them. A line-up this build cannot read is none.
        followsLogbookLineUp = try c.decodeIfPresent(Bool.self, forKey: .followsLogbookLineUp) ?? false
        logbookLineUp = try? c.decodeIfPresent(LoggerLineUp.self, forKey: .logbookLineUp)
        // Absent before schema 4. This decoder cannot see the schema, so it does not decide: the
        // migration sets it on the inputs of a project saved by an earlier build.
        legacyFirstLap = try c.decodeIfPresent(Bool.self, forKey: .legacyFirstLap) ?? false
        // Absent before schema 5, and left to the migration for the same reason.
        legacyCornersPerLap = try c.decodeIfPresent(Bool.self, forKey: .legacyCornersPerLap) ?? false
        // Absent before schema 6; the migration sets it on a schema-5 project.
        legacyCornersOnlyDropped = try c.decodeIfPresent(Bool.self, forKey: .legacyCornersOnlyDropped) ?? false
        // Absent before schema 7; the migration sets it on an older project.
        legacyExactDistances = try c.decodeIfPresent(Bool.self, forKey: .legacyExactDistances) ?? false
        // Absent before schema 8; the migration sets it on an older project.
        legacyNoGripNotes = try c.decodeIfPresent(Bool.self, forKey: .legacyNoGripNotes) ?? false
        // Absent before schema 10; the migration sets it on an older project.
        legacyUnsoundSpeedShown = try c.decodeIfPresent(Bool.self, forKey: .legacyUnsoundSpeedShown) ?? false
        // Absent before schema 12; the migration sets them on an older project.
        legacyGapAtReferenceEnd = try c.decodeIfPresent(Bool.self, forKey: .legacyGapAtReferenceEnd) ?? false
        legacyMappedGUnchecked = try c.decodeIfPresent(Bool.self, forKey: .legacyMappedGUnchecked) ?? false
        // Absent before schema 14; the migration sets it on an older project.
        legacyGripUsedUnchecked = try c.decodeIfPresent(Bool.self, forKey: .legacyGripUsedUnchecked) ?? false
        // Absent before schema 15; the migration sets it on an older project.
        legacyGripTurnsAsRecorded = try c.decodeIfPresent(Bool.self, forKey: .legacyGripTurnsAsRecorded) ?? false
        // Absent before schema 17; the migration sets it on an older project.
        legacyNumberedChannels = try c.decodeIfPresent(Bool.self, forKey: .legacyNumberedChannels) ?? false
        // Absent before schema 21; the migration sets it on an older project.
        legacyFirstRecordingOnly = try c.decodeIfPresent(Bool.self, forKey: .legacyFirstRecordingOnly) ?? false
        // Absent before schema 25; the migration sets it on an older project.
        legacyLapsAcrossStops = try c.decodeIfPresent(Bool.self, forKey: .legacyLapsAcrossStops) ?? false
        legacyOwnTraffic = try c.decodeIfPresent(Bool.self, forKey: .legacyOwnTraffic) ?? false
        sessionTraffic = try c.decodeIfPresent([TrafficSpan].self, forKey: .sessionTraffic) ?? []
        // Absent before schema 10, where the flag above keeps every reading, so it is never read.
        unsoundBridgeSeconds =
            try c.decodeIfPresent(Double.self, forKey: .unsoundBridgeSeconds) ?? Self.defaultUnsoundBridgeSeconds
    }
}
