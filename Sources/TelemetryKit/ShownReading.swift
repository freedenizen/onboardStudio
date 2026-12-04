import Foundation

/// A channel as a project shows it through the stretches where the GPS was unsound (#780): the
/// readings inside them are left out, a short stretch is bridged from the sound readings either
/// side, and a longer one has no reading at all.
///
/// The channel itself is not changed: export, Line Up with…, coaching and the import report read
/// it as the file has it. Only what an object draws goes through this.
public struct ShownReading: Sendable, Equatable {
    /// The longest stretch bridged by default, in seconds.
    public static let defaultBridgeSeconds = 3.0

    /// The channel without the readings inside the left-out stretches, so that it runs straight
    /// from the last sound reading before a bridged stretch to the first after it.
    public let channel: Channel
    /// Where there is no reading: each stretch longer than the bridge, and a short one with no
    /// sound reading on one side of it. In time order.
    public let noReading: [GPSQuality.Gap]

    public init(channel: Channel, noReading: [GPSQuality.Gap]) {
        self.channel = channel
        self.noReading = noReading
    }

    /// `channel` read around `stretches` (in time order, not overlapping), bridging those no
    /// longer than `bridgeSeconds`. `nil` when nothing would change, so a session whose stretches
    /// miss the channel reads exactly as before.
    public static func make(
        _ channel: Channel, leavingOut stretches: [GPSQuality.Gap], bridgeSeconds: Double
    ) -> ShownReading? {
        guard !stretches.isEmpty, !channel.isEmpty else { return nil }
        var times: [Double] = []
        var values: [Double] = []
        times.reserveCapacity(channel.count)
        values.reserveCapacity(channel.count)
        var cursor = StretchCursor(stretches)
        for (time, value) in zip(channel.times, channel.values) where !cursor.covers(time) {
            times.append(time)
            values.append(value)
        }
        var noReading: [GPSQuality.Gap] = []
        for stretch in stretches {
            // A stretch the channel never reaches has nothing to show or to hide.
            guard let first = channel.firstTime, let last = channel.lastTime, stretch.end >= first,
                stretch.start <= last
            else { continue }
            let before = times.contains { $0 < stretch.start }
            let after = times.contains { $0 > stretch.end }
            if stretch.seconds > bridgeSeconds || !before || !after { noReading.append(stretch) }
        }
        guard times.count != channel.count || !noReading.isEmpty else { return nil }
        return ShownReading(
            channel: Channel(
                role: channel.role, name: channel.name, unit: channel.unit, times: times, values: values,
                interpolation: channel.interpolation),
            noReading: noReading)
    }

    /// The value shown at `time`: `nil` where there is no reading.
    public func value(at time: Double) -> Double? {
        hasReading(at: time) ? channel.value(at: time) : nil
    }

    /// Whether anything is shown at `time`.
    public func hasReading(at time: Double) -> Bool {
        // The first stretch that ends at or after `time`; the stretches are in order.
        var low = 0
        var high = noReading.count
        while low < high {
            let mid = (low + high) / 2
            if noReading[mid].end < time { low = mid + 1 } else { high = mid }
        }
        return low == noReading.count || noReading[low].start > time
    }
}

extension TelemetrySession {
    /// Leaves the readings inside `unsoundStretches` out of what `roles` show (#780), bridging
    /// the stretches no longer than `bridgeSeconds`. Set by a project created since schema 10 on
    /// its data inputs' sessions; one saved before shows every reading as it always did.
    public mutating func leaveOutUnsound(of roles: [ChannelRole], bridgingUpTo bridgeSeconds: Double) {
        leavesOutUnsoundSpeed = true
        for role in roles {
            guard let channel = channels[role] else { continue }
            shownReadings[role] = ShownReading.make(
                channel, leavingOut: unsoundStretches, bridgeSeconds: bridgeSeconds)
        }
    }

    /// The stretches what this session shows leaves out of its speed: the unsound ones when a
    /// project asked for that (`leaveOutUnsound(of:bridgingUpTo:)`), else none.
    public var speedLeftOut: [GPSQuality.Gap] { leavesOutUnsoundSpeed ? unsoundStretches : [] }

    /// `role`'s value at `time` as an object shows it: `nil` where it has no reading.
    public func shownValue(of role: ChannelRole, at time: Double) -> Double? {
        if let shown = shownReadings[role] { return shown.value(at: time) }
        return self[role]?.value(at: time)
    }
}
