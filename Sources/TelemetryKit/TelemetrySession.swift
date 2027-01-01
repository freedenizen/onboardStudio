import Foundation

/// Descriptive information about where a session came from.
public struct SessionInfo: Sendable, Equatable, Codable {
    public var sourceFormat: String
    public var sourceFileName: String?
    public var title: String?
    public var trackName: String?
    public var driverName: String?
    public var createdAt: Date?
    public var notes: String?

    public init(
        sourceFormat: String,
        sourceFileName: String? = nil,
        title: String? = nil,
        trackName: String? = nil,
        driverName: String? = nil,
        createdAt: Date? = nil,
        notes: String? = nil
    ) {
        self.sourceFormat = sourceFormat
        self.sourceFileName = sourceFileName
        self.title = title
        self.trackName = trackName
        self.driverName = driverName
        self.createdAt = createdAt
        self.notes = notes
    }
}

/// A complete imported data file: channels keyed by role, laps, and source metadata.
public struct TelemetrySession: Sendable {
    public var info: SessionInfo
    public private(set) var channels: [ChannelRole: Channel]
    public var laps: [Lap]
    /// Sector times, measured once when the session was built. `nil` when the file has no laps
    /// or no distance to divide, which is every session recorded without GPS.
    public var sectors: SectorAnalysis?
    /// What the circuit calls its corners, in driving order from the start/finish.
    ///
    /// Strings, not numbers: Sonoma runs 1, 2, 3, **3a**, 4, **4a**, … and letter suffixes are
    /// common. Empty until the driver sets them — no open source publishes corner numbering
    /// (`docs/tracks-and-sectors.md`), so like sector geometry it is drawn, never fetched.
    public var cornerLabels: [String] = []
    /// The circuit's turn names, each pinned to its apex (#548). When there are any they are used
    /// and `cornerLabels` is not: read both through `cornerNames(for:)`.
    public var turnNames: [TurnName] = []
    /// `turnNames` are the circuit's turns, set by hand (#794): every lap is measured at those turns
    /// and nowhere else, whatever its curvature finds (`HandSetTurns`). `false` finds the corners
    /// on the laps, as before, and the names only name them.
    public var turnsSetByHand = false
    /// Every corner the reference lap finds is a corner, as builds before #585 read them; `false`
    /// keeps only the corners most of the session's laps agree on (`agreedCorners(of:)`). Set
    /// from the data input of a project saved before that, so its map, sectors and coaching
    /// number the corners they always did.
    public var legacyCornersPerLap = false
    /// The session's laps only take corners away from the reference lap, as builds between #585
    /// and #598 read them; `false` also adds the corners most laps find that it does not. Set
    /// from the data input of a project saved by one of those builds.
    public var legacyCornersOnlyDropped = false
    /// Coaching gives distances to the metre whatever the GPS, and reads a brake point through a
    /// dropout, as builds before #555 did. Set from the data input of a project saved by one of
    /// them, so its Corner Callouts keep their words.
    public var legacyExactDistances = false
    /// Coaching says nothing of grip, as builds before #558 did. Set from the data input of a
    /// project saved by one of them, so its Corner Callouts keep their words.
    public var legacyNoGripNotes = false
    /// The roles a mapping the user made (an input's, the project's or the global one in Settings)
    /// sent a column to, rather than the importer choosing (#818). Set by the project's import;
    /// empty for a session read any other way.
    public var mappedByUser: Set<ChannelRole> = []
    /// The attribute mapping it was read with (#931), as short text that is empty for none, so whoever
    /// keeps a figure of it can say which mapping the figure is from.
    ///
    /// With how its samples were resampled and smoothed (#935), of which every figure is made too.
    public var mappingKey = ""
    /// `mappingKey` with the calculated fields it was read with (#935): of those no figure is made, but whoever
    /// holds the session has other channels with others. Empty for a file read as it is.
    public var readingKey = ""
    /// Coaching's gap is the delta where the reference lap ends, and it reads mapped G without
    /// checking it against the GPS, as builds before #818 did. Set from the data input of a
    /// project saved by one of them, so its debrief and Corner Callouts keep their words.
    public var legacyGapAtReferenceEnd = false, legacyMappedGUnchecked = false
    /// Coaching's grip read without a car's limit — a Corner Callout's, against the two laps' own
    /// envelope — takes each lap's lateral G the way its logger counted a turn, as builds before
    /// #830 did; against a limit it is right positive either way. Set from the data input of a
    /// project saved by one of them, so its Corner Callouts keep their words.
    public var legacyGripTurnsAsRecorded = false
    /// Stretches the driver marked as held up by traffic or a flag (#571), in session time. Not
    /// read from the file: whoever reads the session for coaching puts the marks the project or
    /// the logbook keeps here first, so every reading of it leaves the same corners out.
    public var traffic: [TrafficSpan] = []
    /// Stretches where the driver said a traffic suggestion was wrong (#572), in session time: a
    /// suggestion they cover is not offered again.
    public var dismissedTraffic: [LapProfile.Window] = []
    /// What the onboard video showed ahead (#573), one sample a second in session time: read from
    /// the clips by whoever reads this session for coaching, when they have been read for traffic.
    public var pictureSamples: [PictureSample] = []
    /// Stretches another car's log puts it close ahead of this one (#574), in session time: read
    /// from the Logbook's sessions on the same clock by whoever reads this one for coaching.
    public var carsAhead: [CarAhead] = []
    /// Laps the driver said do not count (#554): traffic, a flag, an off. Not read from the file,
    /// and never put on the session a project renders, so the video's overlays count every lap;
    /// whoever reads the session for analysis — the Logbook, the Coaching window, `onboard
    /// coach` — puts the marks here first, and the best, optimal and rolling laps and the
    /// consistency figures then leave those laps out.
    public var lapMarks: [LapMark] = []
    /// The unit a channel was *recorded* in, for every role the builder converted to its canonical
    /// unit. `channels[.speed].unit` is always m/s by the time anyone reads it, so this is the
    /// only record of whether the file said mph or kph — which is what *Automatic* in the speed
    /// unit chain means. Kept on the session rather than the channel so that resampling and
    /// smoothing, which rebuild channels, cannot lose it.
    public var recordedUnits: [ChannelRole: TelemetryUnit] = [:]
    /// Channels by the role an earlier build gave them (#921): `canbus:10024` from a RaceChrono
    /// archive is `rpm` now that its id is understood. A lookup by the old role finds the channel;
    /// it is not listed under it. Empty for a project that still reads them the old way.
    public internal(set) var earlierRoles: [ChannelRole: ChannelRole] = [:]
    /// Every column the file offered, in file order — including the ones no channel was built
    /// from. The session keeps only the columns it could make sense of, so without this there is
    /// no way to offer a user a column the importer ignored, which is exactly the column they
    /// most often need to point an attribute at (#111).
    public var sourceColumns: [String] = []
    /// What became of every column of the file (#149). Kept on the session because the decisions
    /// are made while it is built and cannot be reconstructed from the channels that survived.
    public var importReport = ImportReport()
    /// Start/finish and sector gates the file carried (#71). Empty for the formats that carry
    /// none, which is all of them but Racelogic's VBO.
    public var lapGeometry = LapGeometry()
    /// The stretches the file was recorded in, where its logger was stopped and started again (#1002); empty for one
    /// recorded in one go. Timed from any line, it has no lap and no run across two of them (#1021, #1094).
    public internal(set) var recordings: [ClosedRange<Double>] = []
    /// Its standing starts and stops (#553), when whoever read it asked for them to be measured or
    /// it has no laps of its own; `nil` when they were not measured.
    public var performance: PerformanceRuns.Result?
    /// How far the positions can be trusted (#555), measured from the file's own positions before
    /// any resampling; `nil` without positions.
    public var gpsQuality: GPSQuality?
    /// Set when its other channels were resampled or smoothed and its positions left as recorded (#935).
    var recorded: RecordedBasis?
    /// Whether its positions were resampled or smoothed, and so its laps timed on those rather than on the
    /// file's own (#935): only in a video with such settings of its own.
    public internal(set) var positionsWorkedOn = false
    /// The channels there were when its calculated fields were worked out (#935): the file's and those worked out
    /// from its positions. What a field finds to read, other than another field. The deltas and the GPS's rate come
    /// after, and a field that took a column's name is in `channels` in its place.
    public internal(set) var rolesBeforeFields: Set<ChannelRole> = []
    /// The roles whose channels the builder worked out from the positions rather than read from
    /// the file (#753). Replacing such a channel takes its role out.
    public private(set) var derivedFromPositions: Set<ChannelRole> = []
    /// The roles whose channels are from another logger of the drive (#936, `join(_:fields:)`); empty for a session
    /// that is its own file's alone.
    public internal(set) var joinedRoles: Set<ChannelRole> = []
    /// The other loggers whose files were not found when it was read, by their bytes' hash (#936): once one is
    /// back, the session is to be read again.
    public var loggersNotFound: Set<String> = []
    /// What objects show of a role whose readings inside `unsoundStretches` a project leaves out
    /// (#780), by role; empty when nothing is left out, so every object reads the channel as it
    /// is. Replacing or removing the channel takes its role out.
    public internal(set) var shownReadings: [ChannelRole: ShownReading] = [:]
    /// Whether a project asked for the readings inside `unsoundStretches` to be left out of what
    /// it shows (#780): its Stat Card's top speed then leaves them out too (`speedLeftOut`).
    public internal(set) var leavesOutUnsoundSpeed = false

    public init(info: SessionInfo, channels: [Channel], laps: [Lap] = [], sectors: SectorAnalysis? = nil) {
        self.info = info
        self.channels = Dictionary(channels.map { ($0.role, $0) }, uniquingKeysWith: { first, _ in first })
        self.laps = laps
        self.sectors = sectors
    }

    /// The unit `role` was recorded in: what the file said before canonicalisation, or the
    /// channel's own unit when nothing was converted.
    public func recordedUnit(of role: ChannelRole) -> TelemetryUnit? {
        recordedUnits[role] ?? self[role]?.unit
    }

    /// Falls back to the role's `legacyAlias`, so a project saved when CAN channels were filed
    /// as `obd:` still finds them now that they import as `canbus:`; then to the channel an
    /// earlier build gave this role (`earlierRoles`).
    public subscript(role: ChannelRole) -> Channel? {
        if let channel = channels[role] { return channel }
        if let channel = role.legacyAlias.flatMap({ channels[$0] }) { return channel }
        return earlierRoles[role].flatMap { channels[$0] }
    }

    public mutating func add(_ channel: Channel) {
        channels[channel.role] = channel
        derivedFromPositions.remove(channel.role)
        shownReadings[channel.role] = nil
    }

    /// Adds a channel worked out from the positions, as the builder does when the file has none.
    public mutating func addDerivedFromPositions(_ channel: Channel) {
        add(channel)
        derivedFromPositions.insert(channel.role)
    }

    /// Whether `role`'s channel was worked out from the positions rather than given by the file.
    public func isDerivedFromPositions(_ role: ChannelRole) -> Bool {
        channels[role] != nil && derivedFromPositions.contains(role)
    }

    /// The stretches the Logbook's figures leave out (#753); empty when the GPS was sound
    /// throughout or the session has none.
    public var unsoundStretches: [GPSQuality.Gap] { gpsQuality?.unsoundStretches ?? [] }

    public mutating func remove(_ role: ChannelRole) {
        channels[role] = nil
        derivedFromPositions.remove(role)
        shownReadings[role] = nil
    }

    /// Channels ordered: standard roles first (in a fixed order), then vehicle/aux alphabetically.
    public var orderedChannels: [Channel] {
        channels.values.sorted { lhs, rhs in
            let l = Self.sortKey(lhs.role)
            let r = Self.sortKey(rhs.role)
            return l == r ? lhs.name < rhs.name : l < r
        }
    }

    /// Earliest and latest sample time across all channels.
    public var timeRange: ClosedRange<Double>? {
        let starts = channels.values.compactMap(\.firstTime)
        let ends = channels.values.compactMap(\.lastTime)
        guard let start = starts.min(), let end = ends.max(), start.isFinite, end.isFinite, start <= end else {
            return nil
        }
        return start...end
    }

    public var duration: Double { timeRange.map { $0.upperBound - $0.lowerBound } ?? 0 }

    public var hasPosition: Bool { channels[.latitude] != nil && channels[.longitude] != nil }

    private static let standardOrder: [ChannelRole] = [
        .time, .latitude, .longitude, .altitude, .speed, .heading, .distance, .lap,
        .longitudinalG, .lateralG, .rpm, .gear, .throttle, .brake, .lapDelta, .speedDelta, .projectedLap, .accuracy,
        .gpsRate,
        .gripUsed,
        .gpsUpdate,
        .gpsDelay,
    ]

    private static func sortKey(_ role: ChannelRole) -> String {
        if let index = standardOrder.firstIndex(of: role) {
            return String(format: "0%03d", index)
        }
        switch role {
        case .obd(let name): return "1\(name)"
        case .canbus(let name): return "1\(name)"
        case .aux(let name): return "2\(name)"
        default: return "3\(role.identifier)"
        }
    }
}
