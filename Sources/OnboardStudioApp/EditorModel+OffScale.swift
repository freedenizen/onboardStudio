import Foundation
import ProjectModel
import RenderKit
import TelemetryKit

/// What a binding read, for the scale cache: the binding, and enough of the channel to know it is
/// the same channel of the same file.
struct ScaleExcursionKey: Hashable {
    var binding: ScaleCheck.Binding
    var channel: ChannelFingerprint
}

/// A channel told from another without comparing every sample: a remapped column, a new unit or
/// a re-read file changes at least one of these.
struct ChannelFingerprint: Hashable {
    var name: String
    var unit: TelemetryUnit
    var count: Int
    var firstTime: Double?
    var lastTime: Double?
    var samples: [Double]

    init(_ channel: Channel) {
        name = channel.name
        unit = channel.unit
        count = channel.count
        firstTime = channel.firstTime
        lastTime = channel.lastTime
        let values = channel.values
        samples = values.isEmpty ? [] : [values[0], values[values.count / 2], values[values.count - 1]]
    }
}

/// A session told from another, for the likely-column cache.
struct SessionFingerprint: Hashable {
    var inputID: InputID
    var channels: [ChannelRole: ChannelFingerprint]
}

/// What the editor has measured of its sessions' channels, kept so it is measured once (#789).
struct MeasuredChannels {
    /// How far each dial's or bar's value goes past its scale, by binding and the channel it read.
    var scaleExcursions: [ScaleExcursionKey: ScaleExcursion] = [:]
    /// The likeliest unnamed columns and axes for each attribute, by session.
    var likelyColumns: [SessionFingerprint: LikelyMeasurement] = [:]
    /// What the column menu says beside each column, by data input, with the channels it was read
    /// from: it holds as long as the input's session still has them (#973).
    var columnDetails: [InputID: (channels: [ChannelRole: Channel], details: [String: String])] = [:]
}

/// A dial or a bar whose value spends much of its session past its scale (#789).
struct OffScaleReading {
    var excursion: ScaleExcursion
    var scale: ClosedRange<Double>
    /// What it reads, as the attribute table names it ("RPM").
    var attribute: String
    /// The data file's column, when it is a name of its own rather than the attribute's.
    var column: String?
}

extension EditorModel {
    /// How far `object`'s value goes past its scale, when it does for more of the session than
    /// the threshold allows; `nil` for an object that is no dial or bar, or that stays on its scale.
    func offScale(_ object: DisplayObject) -> OffScaleReading? {
        let app = SpeedUnitSetting(rawValue: UserDefaults.standard.value(for: Preferences.speedUnit)) ?? .automatic
        let global = AttributeMappingTable(json: UserDefaults.standard.value(for: Preferences.attributeMappings))
        guard
            let binding = ScaleCheck.binding(
                for: object, in: project, sessions: sessions, appSpeedUnit: app, regionalSpeedUnit: .regional(),
                globalAttributeMappings: global),
            let session = sessions[binding.inputID], let role = ChannelRole(identifier: binding.channel),
            let channel = session[role]
        else { return nil }
        let key = ScaleExcursionKey(binding: binding, channel: ChannelFingerprint(channel))
        let excursion: ScaleExcursion
        if let known = measured.scaleExcursions[key] {
            excursion = known
        } else {
            guard let fresh = ScaleCheck.excursion(of: binding, in: session) else { return nil }
            // Every scale typed in is a binding of its own: keep the cache from growing for ever.
            if measured.scaleExcursions.count > 256 { measured.scaleExcursions.removeAll() }
            measured.scaleExcursions[key] = fresh
            excursion = fresh
        }
        guard excursion.isOffScale() else { return nil }
        let attribute = ChannelRole.pickerTitle(forIdentifier: binding.channel)
        let ownName = ![attribute, binding.channel].contains {
            channel.name.caseInsensitiveCompare($0) == .orderedSame
        }
        return OffScaleReading(
            excursion: excursion, scale: binding.scale, attribute: attribute, column: ownName ? channel.name : nil)
    }

    /// The dials and bars on show that read past their scales for much of the session.
    var objectsOffScale: [DisplayObject] {
        project.displayObjects.filter { $0.isVisible && offScale($0) != nil }
    }

    /// The likeliest unnamed columns for each attribute in `inputID`'s session (#789), and the
    /// likeliest accelerometer axes for Lateral G and Longitudinal G (#817), measured once per
    /// session.
    func likelyColumns(for inputID: InputID?) -> [ChannelRole: [String]] {
        measuredLikely(for: inputID)?.columns ?? [:]
    }

    /// What the column menu says beside each likely column that is no axis, by attribute (#894).
    func likelyNotes(for inputID: InputID?) -> [ChannelRole: [String: String]] {
        measuredLikely(for: inputID)?.notes ?? [:]
    }

    /// The likeliest accelerometer axes for each G attribute in `inputID`'s session, with how each
    /// follows the car and whether it does so reversed (#817).
    func likelyAxes(for inputID: InputID?) -> [ChannelRole: [UnnamedChannels.AxisCandidate]] {
        measuredLikely(for: inputID)?.axes ?? [:]
    }

    /// What tells the columns of `inputID`'s file apart, by column: a range is a walk over every
    /// sample, so it is measured once per session, not on every redraw of the attribute window
    /// (#973). Comparing the channels costs nothing while they are the same ones.
    func columnDetails(for inputID: InputID?) -> [String: String] {
        guard let inputID, let session = sessions[inputID] else { return [:] }
        if let known = measured.columnDetails[inputID], known.channels == session.channels { return known.details }
        let details = SourceColumnList.details(in: session)
        measured.columnDetails[inputID] = (session.channels, details)
        return details
    }

    private func measuredLikely(for inputID: InputID?) -> LikelyMeasurement? {
        guard let inputID, let session = sessions[inputID],
            UnnamedChannels.count(in: session) > 0 || !UnnamedChannels.axisCandidates(in: session).isEmpty
        else { return nil }
        let fingerprint = SessionFingerprint(
            inputID: inputID,
            channels: session.channels.reduce(into: [:]) { $0[$1.key] = ChannelFingerprint($1.value) })
        if let known = measured.likelyColumns[fingerprint] { return known }
        let columns = UnnamedChannels.likelyColumns(in: session)
        let likely = LikelyMeasurement(
            columns: columns.columns, notes: columns.notes, axes: UnnamedChannels.likelyAxes(in: session))
        measured.likelyColumns[fingerprint] = likely
        return likely
    }
}

/// What the column menu offers first for a session: the likeliest columns for each attribute, and
/// for the G attributes, how each axis follows the car (#789, #817).
struct LikelyMeasurement {
    var columns: [ChannelRole: [String]]
    /// What the menu says beside each likely column that is no axis (#894), by attribute and column.
    var notes: [ChannelRole: [String: String]]
    var axes: [ChannelRole: [UnnamedChannels.AxisCandidate]]
}
