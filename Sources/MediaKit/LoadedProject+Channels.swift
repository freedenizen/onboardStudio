import ProjectModel
import TelemetryKit

/// What a session's channels were measured to be: a walk over every sample of every channel, and a
/// correlation for some, so it is done once when the session is loaded and kept (#973).
struct ChannelMeasurement: Sendable {
    /// The channels that were measured, to tell whether a session still has them.
    private let channels: [ChannelRole: Channel]
    private let earlierRoles: [ChannelRole: ChannelRole]
    let summaries: [ChannelSummary]

    /// Called for each session measured, for a test to count them.
    @TaskLocal static var onMeasure: (@Sendable () -> Void)?

    init(_ session: TelemetrySession) {
        Self.onMeasure?()
        channels = session.channels
        earlierRoles = session.earlierRoles
        let earlier = Dictionary(grouping: session.earlierRoles.keys) { session.earlierRoles[$0] }
        // Measuring the turn direction costs a correlation per channel, so only channels that
        // could plausibly carry a steering angle or a lateral acceleration are measured.
        summaries = session.orderedChannels.map { channel in
            var summary = ChannelSummary(
                identifier: channel.role.identifier, name: channel.name, unit: channel.unit.symbol,
                minValue: channel.minValue, maxValue: channel.maxValue,
                rightTurnCorrelation: Self.turnsWith(channel)
                    ? TurnDirection.reading(for: channel, in: session)?.correlation : nil)
            summary.earlierIdentifiers = (earlier[channel.role] ?? []).map(\.identifier).sorted()
            return summary
        }
    }

    /// Whether these are still `session`'s channels. Cheap while they are: an array compared with
    /// a copy of itself is equal without a sample being looked at.
    func describe(_ session: TelemetrySession) -> Bool {
        channels == session.channels && earlierRoles == session.earlierRoles
    }

    /// Whether a channel is worth measuring a turn direction for: the lateral acceleration role,
    /// or anything whose name looks like a steering angle.
    static func turnsWith(_ channel: Channel) -> Bool {
        if channel.role == .lateralG { return true }
        let words = (channel.role.identifier + " " + channel.name).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.contains { $0.hasPrefix("steer") || $0 == "swa" }
    }
}

extension ProjectCompiler.LoadedProject {
    /// Identifier, name and value range of every channel of every loaded data input.
    ///
    /// Measured when the project was loaded, so a view can read it as often as it likes. A session
    /// put in `sessions` by hand since then is measured here, on every read.
    public var channelSummaries: [InputID: [ChannelSummary]] {
        sessions.reduce(into: [:]) { summaries, entry in
            summaries[entry.key] = measurement(of: entry.key, entry.value).summaries
        }
    }

    /// Puts the driver's traffic marks (#571) on the sessions, once they are imported, so marking a corner re-reads no
    /// file: everything that reads the session for coaching sees them. They are the Logbook's for a session it has (#937).
    mutating func markTraffic() {
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        for id in Array(sessions.keys) {
            sessions[id]?.traffic = project.traffic(for: id) { logbook.entry(id: $0) }
        }
    }

    /// Measures the sessions' channels, taking from `previous` what it measured of the same ones:
    /// the app loads the project again after every edit, and few edits read a file again.
    mutating func measureChannels(reusing previous: Self? = nil) {
        measuredChannels = sessions.reduce(into: [:]) { measured, entry in
            measured[entry.key] = (previous ?? self).measurement(of: entry.key, entry.value)
        }
    }

    /// What was measured of `session`, when it still has the channels it had then; else afresh.
    private func measurement(of id: InputID, _ session: TelemetrySession) -> ChannelMeasurement {
        if let known = measuredChannels[id], known.describe(session) { return known }
        return ChannelMeasurement(session)
    }
}
