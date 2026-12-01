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

    public init(number: Int, time: Double, start: Double? = nil) {
        self.number = number
        self.time = time
        self.start = start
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

    public init(info: SessionInfo, times: [Double], columns: [RawColumn], lapMarkers: [RawLapMarker] = []) {
        self.info = info
        self.times = times
        self.columns = columns
        self.lapMarkers = lapMarkers
    }

    public var rowCount: Int { times.count }

    public func column(named name: String) -> RawColumn? {
        columns.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}
