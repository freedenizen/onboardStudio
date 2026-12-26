import Foundation

/// A parsed column as produced by an importer, before it becomes a `Channel`.
public struct RawColumn: Sendable, Equatable {
    public var name: String
    public var unit: TelemetryUnit
    /// Origin of the column within the file (e.g. RaceChrono's "100: gps", "calc", "200: obd").
    public var source: String?
    /// The importer's best guess for the column's role; `nil` means "unmapped".
    public var suggestedRole: ChannelRole?
    public var interpolation: InterpolationPolicy
    /// Sample values aligned to `RawTable.times`; `nil` where the row had no value.
    public var values: [Double?]
    /// What builds before the importer learned its name made of the column (#921); `nil` for a
    /// column that has always been read as it is.
    public var earlier: Earlier?

    /// A column as an earlier build read it. What was saved outside a project under the old name —
    /// the mapping in Settings, a template's objects — still finds the column by it
    /// (`ColumnMapper`, `TelemetrySession.earlierRoles`), and a project saved by such a build has
    /// the column read this way altogether (`SessionBuilder.Options.legacyNumberedChannels`).
    public struct Earlier: Sendable, Equatable {
        public var name: String
        public var unit: TelemetryUnit
        public var suggestedRole: ChannelRole?
        /// Its place among the table's columns.
        public var place: Int

        public init(name: String, unit: TelemetryUnit, suggestedRole: ChannelRole?, place: Int) {
            self.name = name
            self.unit = unit
            self.suggestedRole = suggestedRole
            self.place = place
        }
    }

    public init(
        name: String,
        unit: TelemetryUnit = .none,
        source: String? = nil,
        suggestedRole: ChannelRole? = nil,
        interpolation: InterpolationPolicy = .linear,
        values: [Double?] = []
    ) {
        self.name = name
        self.unit = unit
        self.source = source
        self.suggestedRole = suggestedRole
        self.interpolation = interpolation
        self.values = values
    }
}

/// An explicit lap boundary recorded in the file (e.g. RaceRender `# Lap N:` tags).
public struct RawLapMarker: Sendable, Equatable {
    public var number: Int
    /// When the lap ended.
    public var time: Double
    /// When the lap began, where the file says so (#477): RaceChrono's archive lists every lap
    /// with a start of its own, and its first lap starts at the first crossing of the line, not
    /// at the start of the log. `nil` for a file that only marks where laps end (RaceRender's
    /// `# Lap N:` tags): then a lap begins where the one before ended, the first with the data.
    public var start: Double?
    /// `false` for a lap that was never finished and is not the file's last (#1002): the lap being
    /// driven when a RaceChrono session was stopped, in a file that goes on with the session as it
    /// was resumed. `time` is then where that recording ended, not a crossing of the line, and no
    /// lap begins there.
    public var isComplete: Bool

    public init(number: Int, time: Double, start: Double? = nil, isComplete: Bool = true) {
        self.number = number
        self.time = time
        self.start = start
        self.isComplete = isComplete
    }
}

/// The importer's output: a time axis, columns, explicit lap markers and metadata.
/// `SessionBuilder` turns it into a `TelemetrySession`.
public struct RawTable: Sendable {
    public var info: SessionInfo
    /// Strictly increasing sample times in seconds (same count as every column's values).
    public var times: [Double]
    public var columns: [RawColumn]
    public var lapMarkers: [RawLapMarker]
    /// Start/finish and sector gates the file carried, if it carried any (#71).
    public var lapGeometry = LapGeometry()
    /// Where the file says its GPS receiver had no full fix (#753): the times of the rows it marks
    /// so, as stretches. Only an importer that knows what its format's fix kinds mean reports them,
    /// and the channels carry those rows as they always did; the Logbook's figures leave them out.
    public var withoutFix: [GPSQuality.Gap] = []
    /// The stretches of `times` the file was recorded in, in order, when it says there was more
    /// than one (#1002): a RaceChrono session that was stopped and resumed is one file with a
    /// recording for each time it ran, and the car sat in the paddock between them. Empty for a
    /// file that was recorded in one go, or does not say.
    public var recordings: [ClosedRange<Double>] = []

    public init(info: SessionInfo, times: [Double], columns: [RawColumn], lapMarkers: [RawLapMarker] = []) {
        self.info = info
        self.times = times
        self.columns = columns
        self.lapMarkers = lapMarkers
    }

    public var rowCount: Int { times.count }

    /// The table with every column as an earlier build read it, in that build's order and with no
    /// word of where each came from, for a project saved by one (#921).
    public func readAsEarlier() -> RawTable {
        var table = self
        table.columns =
            columns.enumerated()
            .sorted { ($0.element.earlier?.place ?? $0.offset) < ($1.element.earlier?.place ?? $1.offset) }
            .map { _, column in
                guard let earlier = column.earlier else { return column }
                return RawColumn(
                    name: earlier.name, unit: earlier.unit, suggestedRole: earlier.suggestedRole,
                    values: column.values)
            }
        return table
    }

    /// The table as builds before #1002 read a file recorded in more than one stretch, for a
    /// project saved by one: the first recording and no more of the file, and the laps of the
    /// later ones listed with nothing recorded in them. A file recorded in one go is as it is.
    public func readAsFirstRecording() -> RawTable {
        guard recordings.count > 1, let first = recordings.first else { return self }
        let keep = times.indices.filter { first.contains(times[$0]) }
        var table = self
        table.times = keep.map { times[$0] }
        table.columns = columns.map { column in
            var copy = column
            copy.values = keep.map { $0 < column.values.count ? column.values[$0] : nil }
            return copy
        }
        // The lap each later recording was stopped in was no lap of those builds'.
        table.lapMarkers = lapMarkers.filter(\.isComplete)
        table.recordings = []
        return table
    }

    public func column(named name: String) -> RawColumn? {
        columns.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}
