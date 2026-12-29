import Foundation

/// Turns a `RawTable` into a `TelemetrySession`: drops unmapped columns, converts units to
/// canonical ones, removes empty samples, and derives laps from markers or a lap-number column.
public enum SessionBuilder {
    public struct Options: Sendable {
        /// Override or supply roles per column name (case-insensitive). Wins over `suggestedRole`.
        public var roleOverrides: [String: ChannelRole]
        /// Whether to derive a speed channel from position when the file has none.
        public var deriveSpeedFromPosition: Bool
        /// Whether to derive heading from position when the file has none.
        public var deriveHeadingFromPosition: Bool
        /// Whether to derive distance travelled from position when the file has none.
        public var deriveDistanceFromPosition: Bool
        /// Column name → unit override (e.g. a bare "Speed" column that is really km/h).
        public var unitOverrides: [String: TelemetryUnit]
        /// Attribute → the column that supplies it (#111): the reverse of `roleOverrides`, and the
        /// direction the user asks in — "Brake comes from canbus:front_brake_pressure" rather than
        /// "what is this column?". An attribute named here keeps its column even when an earlier
        /// column in the file would have been guessed into the same role.
        public var sourceColumns: [ChannelRole: String]
        /// Attribute → the unit its numbers are to be *read* in (#111), whatever the file declared.
        /// Attribute-keyed rather than column-keyed so that a unit can be corrected without also
        /// having to name the column, which is the common case: the column was matched correctly
        /// and only its unit is missing or wrong.
        public var sourceUnits: [ChannelRole: TelemetryUnit]
        /// Attributes whose values are read with their sign turned round (#817): an accelerometer
        /// axis that follows the car the other way round. Every reader of the attribute sees the
        /// turned values; the column's own name, where a raw alias keeps it, keeps its own sign.
        public var reversedRoles: Set<ChannelRole> = []
        /// Resample every linear channel to this rate before smoothing (`nil` = keep as recorded).
        public var resampleHertz: Double?
        /// Centred moving-average window applied to linear channels (0 = none).
        public var smoothingSeconds: Double
        /// Leave the positions and the distance as recorded whatever the rate and the smoothing (#935), as the
        /// Logbook does: every lap, run and sector is timed on them, so none moves. Speed and heading worked out
        /// from the positions are then resampled and smoothed themselves. `false` is how a video reads its file.
        public var positionsAsRecorded = false
        /// Additional channels computed from expressions.
        public var calculatedFields: [CalculatedField]
        /// Lap detection from a finish line; `nil` keeps the file's own laps.
        public var finishLine: FinishLine?
        /// With `finishLine` as the start, the finish of a point-to-point course (#552): the session
        /// is timed in runs (`RunDetector`) rather than laps. `nil` for a circuit.
        public var runFinishLine: FinishLine?
        public var ignoreFirstCrossings: Int
        /// How laps are split into sectors. Three equal parts is the convention and costs a
        /// binary search per boundary per lap, so it is always measured rather than asked for.
        public var sectorMode: SectorMode
        /// What the circuit calls its corners, in driving order. Empty leaves them unnamed.
        public var cornerLabels: [String]
        /// The circuit's turn names pinned to their apexes (#548); used instead of `cornerLabels`
        /// when there are any.
        public var turnNames: [TurnName] = []
        /// `turnNames` are the circuit's turns, set by hand (#794; `TelemetrySession.turnsSetByHand`).
        public var turnsSetByHand = false
        /// What counts against the positions (#555).
        public var gpsQuality = GPSQuality.Options()
        /// Read every corner of the reference lap, as before #585, or only drop corners, as between
        /// #585 and #598 (`TelemetrySession.legacyCornersPerLap`, `.legacyCornersOnlyDropped`).
        public var legacyCornersPerLap = false, legacyCornersOnlyDropped = false
        /// Coaching distances to the metre and through dropouts, as before #555.
        public var legacyExactDistances = false
        /// Coaching without grip, as before #558.
        public var legacyNoGripNotes = false
        /// Coaching's gap at the reference lap's end, and mapped G read unchecked, as before #818.
        public var legacyGapAtReferenceEnd = false, legacyMappedGUnchecked = false
        /// The Grip Used channel read from every recorded G sample, whether or not it followed the
        /// car, as before #828.
        public var legacyGripUsedUnchecked = false
        /// Coaching's grip without a car's limit read with lateral G the way the logger counts a
        /// turn, as before #830.
        public var legacyGripTurnsAsRecorded = false
        /// A RaceChrono archive's vehicle channels under the logger's numbers, `canbus_10024` and
        /// `channel_10024`, as before #921. Read by the importer, not the builder.
        public var legacyNumberedChannels = false
        /// Only the first recording of a file recorded in more than one, as before #1002 a
        /// RaceChrono archive of a session that was stopped and resumed was read. Read by the
        /// importer, not the builder.
        public var legacyFirstRecordingOnly = false
        /// The file is another logger's of a session (#936, `readable(in:)`).
        public var isOtherLogger = false
        /// Ignore samples before this point in the file's own time (`nil` = from the beginning).
        ///
        /// Applied before anything else, so the session behaves as if the recording had started
        /// there: laps are detected, deltas computed and channels derived from what is left. A
        /// trimmed-away out-lap does not become lap 1 and does not compete for the best lap.
        public var trimStart: Double?
        /// Ignore samples after this point (`nil` = to the end).
        public var trimEnd: Double?
        /// Read the first lap as builds before #477 did, for a project saved by one: a lap marker
        /// ends a lap that began where the one before ended — the first with the data, so a
        /// RaceChrono archive's first lap swallows the out-lap — and a lap column that starts at
        /// a number other than 0 starts mid-lap, so its first lap is incomplete even when the
        /// column was blank until the car crossed the line.
        public var legacyFirstLap: Bool

        public init(
            roleOverrides: [String: ChannelRole] = [:],
            deriveSpeedFromPosition: Bool = true,
            deriveHeadingFromPosition: Bool = true,
            deriveDistanceFromPosition: Bool = true,
            unitOverrides: [String: TelemetryUnit] = [:],
            sourceColumns: [ChannelRole: String] = [:],
            sourceUnits: [ChannelRole: TelemetryUnit] = [:],
            resampleHertz: Double? = nil,
            smoothingSeconds: Double = 0,
            calculatedFields: [CalculatedField] = [],
            finishLine: FinishLine? = nil,
            runFinishLine: FinishLine? = nil,
            ignoreFirstCrossings: Int = 0,
            sectorMode: SectorMode = .equalDistance(count: SectorMode.defaultCount),
            cornerLabels: [String] = [],
            trimStart: Double? = nil,
            trimEnd: Double? = nil,
            legacyFirstLap: Bool = false
        ) {
            self.trimStart = trimStart
            self.trimEnd = trimEnd
            self.legacyFirstLap = legacyFirstLap
            self.roleOverrides = roleOverrides
            self.deriveSpeedFromPosition = deriveSpeedFromPosition
            self.deriveHeadingFromPosition = deriveHeadingFromPosition
            self.deriveDistanceFromPosition = deriveDistanceFromPosition
            self.unitOverrides = unitOverrides
            self.sourceColumns = sourceColumns
            self.sourceUnits = sourceUnits
            self.resampleHertz = resampleHertz
            self.smoothingSeconds = smoothingSeconds
            self.calculatedFields = calculatedFields
            self.finishLine = finishLine
            self.runFinishLine = runFinishLine
            self.ignoreFirstCrossings = ignoreFirstCrossings
            self.sectorMode = sectorMode
            self.cornerLabels = cornerLabels
        }
    }

    public static func build(_ rawTable: RawTable, options: Options = Options()) -> TelemetrySession {
        let (table, options) = prepared(rawTable, options)
        var channels: [Channel] = []
        var recordedUnits: [ChannelRole: TelemetryUnit] = [:]
        var mapper = ColumnMapper(options: options)

        var report = ImportReport()
        // The positions as they arrived, before resampling gives them the resampler's rate.
        var arrived: [ChannelRole: Channel] = [:]
        // What laps and runs are timed on, before the rest is worked on.
        var recorded = RecordedBasis()
        // Where the channels that have had another role before are now (#921).
        var earlierRoles: [ChannelRole: ChannelRole] = [:]

        for (index, column) in table.columns.enumerated() {
            guard let mapping = mapper.map(column) else {
                report.columns.append(
                    ColumnMapper.reportedColumn(index, column, mapping: nil, built: false, mapper: mapper))
                continue
            }
            let (finalRole, effectiveColumn) = (mapping.role, mapping.column)
            // A column something claimed but no channel came of is a different story from one
            // nothing claimed, so the report is told which happened rather than being handed nil.
            let made = makeChannel(role: finalRole, column: effectiveColumn, times: table.times)
            report.columns.append(
                ColumnMapper.reportedColumn(
                    index, effectiveColumn, mapping: mapping, built: made != nil, mapper: mapper))
            guard var channel = made else { continue }
            let recordedUnit = channel.unit
            channel = channel.convertedToCanonicalUnit()
            if channel.unit != recordedUnit { recordedUnits[finalRole] = recordedUnit }
            if finalRole == .latitude || finalRole == .longitude { arrived[finalRole] = channel }
            recorded.note(finalRole == .speed ? reversing(channel, as: options) : channel)
            channel = resampledAndSmoothed(channel, options: options)
            if let earlier = mapping.earlierRole, earlierRoles[earlier] == nil {
                earlierRoles[earlier] = mapping.rawAlias ?? finalRole
            }
            // Reversed for the attribute; the column under its own name keeps its sign (#817).
            channels.append(reversing(channel, as: options))
            if let alias = mapping.rawAlias {
                channels.append(
                    Channel(
                        role: alias, name: channel.name, unit: channel.unit, times: channel.times,
                        values: channel.values, interpolation: channel.interpolation))
                if channel.unit != recordedUnit { recordedUnits[alias] = recordedUnit }
            }
        }

        var session = TelemetrySession(info: table.info, channels: channels)
        session.recordedUnits = recordedUnits
        session.earlierRoles = earlierRoles
        session.sourceColumns = table.columns.map(\.name)
        session.importReport = report
        session.lapGeometry = rawTable.lapGeometry
        session.noteWork(options, recorded: recorded)
        addDerivedChannels(to: &session, options: options)
        let plain = session
        session.addCalculatedFields(options.calculatedFields)
        session.laps = timedLaps(of: session, table: table, options: options)
        // Pit-lane fragments cannot be the best lap, and every object can read the deltas to it.
        session.laps = LapDeltas.demotingShortLaps(session.laps, distance: session[.distance])
        for channel in LapDeltas.channels(for: session) { session.add(channel) }
        addGPSQuality(
            to: &session, withoutFields: plain, arrived: arrived, withoutFix: table.withoutFix, options: options)
        addGripUsed(to: &session, options: options)
        // Before the sectors, whose corner-aware boundaries are placed between its corners.
        session.readCorners(as: options)
        // After the demotion, so an out-lap cannot be the lap the sectors are measured on.
        session.sectors = Sectors.analyse(mode: options.sectorMode, session: session)
        session.cornerLabels = options.cornerLabels
        session.turnNames = options.turnNames
        session.turnsSetByHand = options.turnsSetByHand
        return session
    }

    /// The Grip Used attribute (#558), read from the GPS on laps whose recorded G does not follow
    /// the car unless the project was saved before that (#828).
    private static func addGripUsed(to session: inout TelemetrySession, options: Options) {
        let checks = options.legacyGripUsedUnchecked ? nil : GChannelCheck.Options()
        if let gripUsed = GripEnvelope.gripUsedChannel(of: session, gChannels: checks) { session.add(gripUsed) }
    }

    // MARK: - Channels

    /// `channel` with its sign turned round when its attribute is to be read reversed (#817).
    private static func reversing(_ channel: Channel, as options: Options) -> Channel {
        guard options.reversedRoles.contains(channel.role) else { return channel }
        return Channel(
            role: channel.role, name: channel.name, unit: channel.unit, times: channel.times,
            values: channel.values.map { $0 == 0 ? 0 : -$0 }, interpolation: channel.interpolation)
    }

    private static func makeChannel(role: ChannelRole, column: RawColumn, times: [Double]) -> Channel? {
        var t: [Double] = []
        var v: [Double] = []
        t.reserveCapacity(times.count)
        v.reserveCapacity(times.count)
        for (index, value) in column.values.enumerated() where index < times.count {
            guard let value, value.isFinite else { continue }
            t.append(times[index])
            v.append(value)
        }
        guard !t.isEmpty else { return nil }
        let interpolation: InterpolationPolicy =
            switch role {
            case .lap, .gear, .gpsUpdate: .step
            default: column.interpolation
            }
        return Channel(
            role: role, name: column.name, unit: column.unit, times: t, values: v, interpolation: interpolation)
    }

    private static func addDerivedChannels(to session: inout TelemetrySession, options: Options) {
        guard let lat = session[.latitude], let lon = session[.longitude] else { return }
        /// Positions already resampled and smoothed give a channel that is; those as recorded do not.
        func workedOnIfDue(_ channel: Channel) -> Channel {
            options.positionsAsRecorded ? resampledAndSmoothed(channel, options: options) : channel
        }
        if options.deriveSpeedFromPosition || session.recorded != nil, session[.speed] == nil,
            let speed = DerivedChannels.speed(latitude: lat, longitude: lon)
        {
            // Where the car stood between two runs is known all the same when the driver wants no such channel.
            session.recorded?.note(speed)
            if options.deriveSpeedFromPosition { session.addDerivedFromPositions(workedOnIfDue(speed)) }
        }
        if options.deriveHeadingFromPosition, session[.heading] == nil,
            let heading = DerivedChannels.heading(latitude: lat, longitude: lon)
        {
            session.addDerivedFromPositions(workedOnIfDue(heading))
        }
        if options.deriveDistanceFromPosition, session[.distance] == nil,
            let distance = DerivedChannels.distance(latitude: lat, longitude: lon)
        {
            session.addDerivedFromPositions(distance)
        }
    }

    // MARK: - Laps

    /// Explicit markers take precedence; otherwise laps come from transitions of a lap-number
    /// channel. Returns an empty array if neither is available.
    static func deriveLaps(table: RawTable, session: TelemetrySession, legacyFirstLap: Bool = false) -> [Lap] {
        let start = session.recordedRange?.lowerBound ?? 0
        let end = session.recordedRange?.upperBound
        if !table.lapMarkers.isEmpty {
            return lapsFromMarkers(
                table.lapMarkers.sorted { $0.time < $1.time }, sessionStart: start, sessionEnd: end,
                legacyFirstLap: legacyFirstLap)
        }
        if let lapChannel = session[.lap] {
            return lapsFromLapNumbers(
                lapChannel, sessionStart: start, sessionEnd: end, legacyFirstLap: legacyFirstLap)
        }
        return []
    }

    /// RaceRender semantics: `# Lap N: t` marks the *end* of lap N at time t. Lap 0 starts at
    /// the session start; each subsequent lap starts where the previous ended.
    ///
    /// A marker that says where its lap began is believed instead (#477). RaceChrono's archive
    /// gives every lap a start, and the first begins at the first crossing of the line: measured
    /// from the start of the data it swallowed the out-lap, was minutes long and still counted as
    /// complete — while the same session's CSV called that lap incomplete. A lap whose own start
    /// was trimmed away begins with the data and is not complete.
    ///
    /// `sessionStart` is where the data actually begins, not zero: a trimmed session — or a file
    /// whose first sample is not at t=0 — would otherwise report its first lap as starting before
    /// any of its data.
    private static func lapsFromMarkers(
        _ markers: [RawLapMarker], sessionStart: Double, sessionEnd: Double?, legacyFirstLap: Bool
    ) -> [Lap] {
        var laps: [Lap] = []
        var start = sessionStart
        for marker in markers where marker.time > sessionStart {
            if let own = marker.start, !legacyFirstLap {
                laps.append(
                    Lap(
                        number: marker.number, start: max(own, sessionStart), end: marker.time,
                        isComplete: marker.isComplete && own >= sessionStart))
            } else {
                laps.append(
                    Lap(number: marker.number, start: start, end: marker.time, isComplete: marker.isComplete))
            }
            start = marker.time
        }
        // The lap still being driven when the data ends began where the last one finished. A lap the
        // file says was never finished (#1002) ended with its recording and not at the line, so no
        // lap began there.
        if let sessionEnd, sessionEnd > start, let last = markers.last, last.isComplete {
            laps.append(Lap(number: last.number + 1, start: start, end: sessionEnd, isComplete: false))
        }
        return laps
    }

    /// Contiguous runs of the same lap number become laps. The first run is marked incomplete
    /// when the data starts mid-lap (its number is not 0) and the last run is incomplete because
    /// the file ends before the next boundary.
    ///
    /// A column that is blank until its first number does not start mid-lap (#477): the number
    /// appears where the lap begins. RaceChrono leaves its lap column empty until the car first
    /// crosses the line, and the lap that starts there is a whole one — it was read as incomplete
    /// because it is numbered 1 and not 0.
    private static func lapsFromLapNumbers(
        _ channel: Channel, sessionStart: Double, sessionEnd: Double?, legacyFirstLap: Bool
    ) -> [Lap] {
        guard !channel.isEmpty else { return [] }
        let beginsWithTheData = legacyFirstLap || channel.times[0] <= sessionStart
        // Lap numbers are small integers; anything else (a corrupt file) is clamped, not trapped on.
        func lapNumber(_ value: Double) -> Int { Int(min(max(value.isFinite ? value.rounded() : 0, -1e6), 1e6)) }
        var runs: [(number: Int, start: Double)] = []
        var current = lapNumber(channel.values[0])
        runs.append((current, channel.times[0]))
        for index in 1..<channel.count {
            let number = lapNumber(channel.values[index])
            if number != current {
                current = number
                runs.append((number, channel.times[index]))
            }
        }
        var laps: [Lap] = []
        for (index, run) in runs.enumerated() {
            let isLast = index == runs.count - 1
            let end = isLast ? sessionEnd : runs[index + 1].start
            let isFirstPartial = index == 0 && run.number != 0 && beginsWithTheData
            laps.append(Lap(number: run.number, start: run.start, end: end, isComplete: !isLast && !isFirstPartial))
        }
        return laps
    }
}

extension SessionBuilder {
    // MARK: - Time axis

    /// Every importer promises a finite, strictly increasing time axis, but a corrupt file can
    /// break that promise; rows with NaN, infinite or non-increasing times are dropped here so
    /// binary searches and time ranges stay valid.
    /// Drops samples and lap markers outside the trim, keeping the file's own timebase: a
    /// trimmed session's times still read as seconds into the original file, so sync, markers and
    /// anything else pointing into it stay pointing at the same moments.
    static func trimmed(_ table: RawTable, from start: Double?, to end: Double?) -> RawTable {
        guard start != nil || end != nil else { return table }
        let lower = start ?? -.infinity
        let upper = end ?? .infinity
        guard lower <= upper else { return table }
        let keep = table.times.indices.filter { table.times[$0] >= lower && table.times[$0] <= upper }
        guard keep.count != table.times.count else { return table }
        var out = table
        out.times = keep.map { table.times[$0] }
        out.columns = table.columns.map { column in
            var copy = column
            copy.values = keep.map { $0 < column.values.count ? column.values[$0] : nil }
            return copy
        }
        out.lapMarkers = table.lapMarkers.filter { $0.time >= lower && $0.time <= upper }
        return out
    }

    private static func prepared(_ table: RawTable, _ options: Options) -> (table: RawTable, options: Options) {
        (trimmed(sanitised(table), from: options.trimStart, to: options.trimEnd), options.readable(in: table))
    }

    static func sanitised(_ table: RawTable) -> RawTable {
        var keep: [Int] = []
        keep.reserveCapacity(table.times.count)
        var last = -Double.infinity
        for (index, time) in table.times.enumerated() where time.isFinite && time > last {
            keep.append(index)
            last = time
        }
        guard keep.count != table.times.count else { return table }
        var out = table
        out.times = keep.map { table.times[$0] }
        out.columns = table.columns.map { column in
            var copy = column
            copy.values = keep.map { $0 < column.values.count ? column.values[$0] : nil }
            return copy
        }
        return out
    }

    /// Runs between a start and a finish line (#552), laps from crossings of one line, or the
    /// file's own laps, in that order of what the options ask for. Timed from a line, a file
    /// recorded in more than one stretch has no lap and no run across two of them (#1002).
    static func timedLaps(of session: TelemetrySession, table: RawTable, options: Options) -> [Lap] {
        if let start = options.finishLine, let finish = options.runFinishLine {
            return RunDetector.detect(in: session, start: start, finish: finish, recordings: table.recordings)
        }
        if let line = options.finishLine {
            return LapDetector.detect(
                in: session, line: line, ignoreFirst: options.ignoreFirstCrossings, recordings: table.recordings)
        }
        return deriveLaps(table: table, session: session, legacyFirstLap: options.legacyFirstLap)
    }
}

/// What times a session's laps and runs beside its positions, as recorded (#935): resampling cuts a channel
/// short by up to a sample, and smoothing can take a stop out of the speed.
struct RecordedBasis: Sendable {
    private(set) var range: ClosedRange<Double>?
    private(set) var speed: Channel?

    mutating func note(_ channel: Channel) {
        if channel.role == .speed, speed == nil { speed = channel }
        guard let first = channel.firstTime, let last = channel.lastTime, first.isFinite, last.isFinite, first <= last
        else { return }
        range = min(first, range?.lowerBound ?? first)...max(last, range?.upperBound ?? last)
    }
}

extension SessionBuilder {
    /// The channel at the rate, and as smooth, as the user asked for.
    fileprivate static func resampledAndSmoothed(_ channel: Channel, options: Options) -> Channel {
        if options.positionsAsRecorded, [.latitude, .longitude, .distance].contains(channel.role) { return channel }
        var channel = channel
        if let hertz = options.resampleHertz, channel.interpolation == .linear {
            channel = Resampler.resample(channel, hertz: hertz)
        }
        guard options.smoothingSeconds > 0 else { return channel }
        return channel.role == .heading
            ? Resampler.smoothHeading(channel, windowSeconds: options.smoothingSeconds)
            : Resampler.smooth(channel, windowSeconds: options.smoothingSeconds)
    }
}

extension SessionBuilder.Options {
    /// Whether the samples are resampled or smoothed at all.
    var worksOnSamples: Bool { (resampleHertz ?? 0) > 0 || smoothingSeconds > 0 }
}

extension TelemetrySession {
    /// `timeRange` of the file as recorded, which a lap begun or ended by the recording has.
    var recordedRange: ClosedRange<Double>? { recorded?.range ?? timeRange }
    /// The speed as recorded, which says where the car stood.
    var recordedSpeed: Channel? { recorded?.speed ?? self[.speed] }

    /// Notes how `options` had its samples worked on, and what was `recorded` where its laps are timed on that.
    fileprivate mutating func noteWork(_ options: SessionBuilder.Options, recorded: RecordedBasis) {
        if options.positionsAsRecorded {
            if options.worksOnSamples || !options.deriveSpeedFromPosition { self.recorded = recorded }
        } else {
            positionsWorkedOn = options.worksOnSamples && hasPosition
        }
    }

    /// Adds the fields that can be worked out, each reading those before it.
    fileprivate mutating func addCalculatedFields(_ fields: [CalculatedField]) {
        rolesBeforeFields = Set(channels.keys)
        for field in fields { try? addCalculatedField(field) }
    }

    /// Reads its corners the way `options` say a project of its build did (#585, #598).
    mutating func readCorners(as options: SessionBuilder.Options) {
        legacyCornersPerLap = options.legacyCornersPerLap
        legacyCornersOnlyDropped = options.legacyCornersOnlyDropped
        legacyExactDistances = options.legacyExactDistances
        legacyNoGripNotes = options.legacyNoGripNotes
        legacyGapAtReferenceEnd = options.legacyGapAtReferenceEnd
        legacyMappedGUnchecked = options.legacyMappedGUnchecked
        legacyGripTurnsAsRecorded = options.legacyGripTurnsAsRecorded
    }
}
