import Foundation
import ProjectModel
import TelemetryKit

/// Whether a dial or a bar reads past the ends of its own scale for much of its session (#789), or
/// sits at its lowest while the car moves when what it reads never rests then (#817): the signs that
/// it is bound to the wrong channel, which until now nothing gave.
///
/// The value is the one the renderer draws — the attribute table's and the object's display unit,
/// the speed's scale in the unit it is drawn in and the gauge's divisor — so what is said is what
/// the video shows. Only words come of it: no value, scale or binding changes, so opening a saved
/// project renders it exactly as before.
public enum ScaleCheck {
    /// What an object's reading depends on: the same binding of the same session reads the same.
    /// The editor keeps a measurement by it, so a session is measured once per binding rather than
    /// on every frame or redraw.
    public struct Binding: Hashable, Sendable {
        public var inputID: InputID
        /// The channel's identifier, as the object names it.
        public var channel: String
        /// The scale's ends as drawn.
        public var scale: ClosedRange<Double>
        /// What the value is divided by before it is drawn (`x1000 rpm`).
        public var divisor: Double
        /// The display unit the value is converted to, when it is converted.
        public var conversion: DisplayUnits.Conversion?

        public init(
            inputID: InputID, channel: String, scale: ClosedRange<Double>, divisor: Double = 1,
            conversion: DisplayUnits.Conversion? = nil
        ) {
            self.inputID = inputID
            self.channel = channel
            self.scale = scale
            self.divisor = divisor
            self.conversion = conversion
        }
    }

    /// The binding of a dial or a bar with a channel, a scale with a span and a data input; `nil`
    /// for any other object, and for a speedometer whose scale still waits for its data (#487).
    public static func binding(
        for object: DisplayObject, in project: Project, sessions: [InputID: TelemetrySession],
        appSpeedUnit: SpeedUnitSetting, regionalSpeedUnit: SpeedDisplayUnit? = nil,
        globalAttributeMappings: AttributeMappingTable
    ) -> Binding? {
        guard let inputID = RenderPlanner.dataInputID(for: object, in: project), sessions[inputID] != nil else {
            return nil
        }
        let speed = RenderPlanner.unitResolver(
            for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
            regionalSpeedUnit: regionalSpeedUnit
        ).speed(object.kind.speedUnit)
        let channel: String
        let low: Double
        let high: Double
        var divisor = 1.0
        switch object.kind {
        case .speedometer(let params), .tachometer(let params), .gauge(let params):
            guard !params.scaleAwaitsData else { return nil }
            let dial = params.drawn(in: speed)
            (channel, low, high) = (dial.channel, dial.minValue, dial.maxValue)
            divisor = dial.valueDivisor
        case .bar(let params):
            let bar = params.drawn(in: speed)
            (channel, low, high) = (bar.channel, bar.minValue, bar.maxValue)
        default:
            return nil
        }
        guard !channel.isEmpty, low < high, low.isFinite, high.isFinite, divisor != 0, divisor.isFinite,
            let role = ChannelRole(identifier: channel), isReadFromAColumn(role)
        else {
            return nil
        }
        let units = RenderPlanner.displayUnits(
            for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
            regionalSpeedUnit: regionalSpeedUnit, globalAttributeMappings: globalAttributeMappings)
        return Binding(
            inputID: inputID, channel: channel, scale: low...high, divisor: divisor,
            conversion: units.conversion(for: channel))
    }

    /// Whether a column of the file is what `role` is read from, so another can be chosen in Map
    /// Attributes: an attribute, or a logger's own channel. A delta or a projected lap is worked
    /// out from the laps, and past its scale says nothing about a column.
    static func isReadFromAColumn(_ role: ChannelRole) -> Bool {
        !role.isStandard || ChannelRole.mappableAttributes.contains(role)
    }

    /// How far `binding`'s value goes past its scale in `session`; `nil` when the session has no
    /// such channel — which the gauges-without-data step already says (#658).
    public static func excursion(
        of binding: Binding, in session: TelemetrySession,
        thresholds: ScaleExcursion.Thresholds = ScaleExcursion.Thresholds()
    ) -> ScaleExcursion? {
        guard let role = ChannelRole(identifier: binding.channel), let channel = session[role] else { return nil }
        let drawn = channel.values.map { value in
            let converted = binding.conversion.flatMap { $0.from.convert(value, to: $0.to) } ?? value
            return converted / binding.divisor
        }
        guard var excursion = ScaleExcursion.measure(drawn, scale: binding.scale, thresholds: thresholds) else {
            return nil
        }
        // By what it reads, not by what kind of object reads it: a gauge or a bar given the RPM
        // is held to it as a tachometer is (#817).
        if thresholds.turningWhileMoving.contains(role), let speed = session[.speed] {
            excursion.shareAtLowestWhileMoving = ScaleExcursion.shareAtLowestWhileMoving(
                drawn, times: channel.times, speed: speed, scale: binding.scale, thresholds: thresholds)
        }
        return excursion
    }
}
