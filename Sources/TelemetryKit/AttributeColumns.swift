import Foundation

/// What a session's file offers the Attributes window (#932): its columns and what tells them apart,
/// the likeliest for each attribute, and what the importer matched on its own.
///
/// Measuring it walks every sample of the channels with no name and correlates some of them (#973), so
/// it is made once for a session, off the main thread, and read from as often as a view likes. A
/// session read with no mapping says what the data says, whatever is mapped later.
public struct AttributeColumns: Sendable {
    /// The columns to choose from, each name once (#789).
    public var columns: [String] = []
    /// What tells a column apart, by column.
    public var details: [String: String] = [:]
    /// The columns with no name likeliest to be each attribute (#789), and what is said of each (#894).
    public var likely = UnnamedChannels.LikelyColumns()
    /// How the likeliest accelerometer axes follow the car, for the G attributes (#817).
    public var likelyAxes: [ChannelRole: [UnnamedChannels.AxisCandidate]] = [:]
    /// The attributes the file supplies, with the column each is read from and the unit it was
    /// recorded in, by the attribute's identifier.
    public var supplied: Set<ChannelRole> = []
    public var sources: [String: String] = [:]
    public var units: [String: TelemetryUnit] = [:]
    /// The unit the file gives each column, by its name in lower case, as columns are matched. Of columns
    /// named alike the first, which is the one read.
    private var columnUnits: [String: TelemetryUnit] = [:]

    public init() {}

    /// The unit `role` is recorded in when it is read from `column`, or from the one the file supplies it with
    /// when that is `nil`. A session measured without its mapping supplies nothing for a column somebody mapped
    /// by hand, or something else, so the column itself is asked (#933).
    public func unit(of role: ChannelRole, from column: String?) -> TelemetryUnit? {
        let supplied = units[role.identifier]
        guard let column, sources[role.identifier]?.caseInsensitiveCompare(column) != .orderedSame else {
            return supplied
        }
        return columnUnits[column.lowercased()] ?? supplied
    }

    public init(
        of session: TelemetrySession, details: [String: String], likely: UnnamedChannels.LikelyColumns,
        likelyAxes: [ChannelRole: [UnnamedChannels.AxisCandidate]]
    ) {
        columns = SourceColumnList.unique(session.sourceColumns)
        self.details = details
        self.likely = likely
        self.likelyAxes = likelyAxes
        supplied = Set(session.orderedChannels.map(\.role))
        for (role, channel) in session.channels {
            sources[role.identifier] = channel.name
            units[role.identifier] = session.recordedUnit(of: role)
        }
        columnUnits = Dictionary(session.importReport.columns.map { ($0.name.lowercased(), $0.unit) }) { first, _ in
            first
        }
    }

    /// Measures `session`. Slow for a long one: call it off the main thread. In a task that has been
    /// cancelled it stops at the next of its parts, and what it returns is not to be used.
    public init(measuring session: TelemetrySession) {
        let worthRanking =
            UnnamedChannels.count(in: session) > 0 || !UnnamedChannels.axisCandidates(in: session).isEmpty
        self.init(
            of: session, details: SourceColumnList.details(in: session),
            likely: worthRanking && !Task.isCancelled
                ? UnnamedChannels.likelyColumns(in: session) : UnnamedChannels.LikelyColumns(),
            likelyAxes: worthRanking && !Task.isCancelled ? UnnamedChannels.likelyAxes(in: session) : [:])
    }
}
