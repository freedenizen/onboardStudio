/// A snapshot of every channel at one moment, plus resolved lap timing.
public struct TelemetrySample: Sendable, Equatable {
    public let time: Double
    public let values: [ChannelRole: Double]
    public let lapTiming: LapTiming
    /// The session's channels by the role an earlier build gave them (`TelemetrySession`).
    var earlierRoles: [ChannelRole: ChannelRole] = [:]

    /// Falls back to the role's `legacyAlias`, then to `earlierRoles` (see
    /// `TelemetrySession.subscript`).
    public subscript(role: ChannelRole) -> Double? {
        if let value = values[role] { return value }
        if let value = role.legacyAlias.flatMap({ values[$0] }) { return value }
        return earlierRoles[role].flatMap { values[$0] }
    }
}

/// Samples a session at arbitrary times. Value type; safe to share across threads.
public struct TelemetrySampler: Sendable {
    public let session: TelemetrySession

    public init(session: TelemetrySession) {
        self.session = session
    }

    /// Interpolated value of one role at `time`, as an object shows it: `nil` inside a stretch
    /// the session's project shows no reading for (#780).
    public func value(of role: ChannelRole, at time: Double) -> Double? {
        session.shownValue(of: role, at: time)
    }

    /// Every channel's value at `time`. Channels without data, or without a reading then (#780), are
    /// omitted.
    public func sample(at time: Double) -> TelemetrySample {
        var values: [ChannelRole: Double] = [:]
        values.reserveCapacity(session.channels.count)
        for (role, channel) in session.channels {
            let value = session.shownReadings[role].map { $0.value(at: time) } ?? channel.value(at: time)
            if let value { values[role] = value }
        }
        return TelemetrySample(
            time: time, values: values, lapTiming: LapTiming.resolve(at: time, laps: session.laps),
            earlierRoles: session.earlierRoles)
    }
}
