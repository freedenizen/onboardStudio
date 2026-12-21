import Foundation
import TelemetryKit

/// The RaceChrono channel types whose names are known (#921), as its CSV v3 export writes them.
///
/// Each was found by pairing an archive with the CSV export of the same session and matching a
/// column. The archive stores the value in the CSV's own unit, so none needs a scale. To add one,
/// do the same with a session that recorded it (`docs/formats.md`): a type that is not here stays
/// a numbered channel, which the driver can map by hand.
enum RaceChronoChannelTypes {
    struct Known: Equatable {
        /// The column's name, before a position or a number.
        var name: String
        /// The text of the CSV's units row, for `TelemetryUnit(parsing:)`; `.C` is how RaceChrono
        /// writes °C.
        var unitText: String
    }

    static let known: [Int: Known] = [
        4: Known(name: "speed", unitText: "m/s"),
        1001: Known(name: "steering_angle", unitText: "deg"),
        1002: Known(name: "brake_pos", unitText: "%"),
        1004: Known(name: "gear", unitText: ""),
        1033: Known(name: "brake_pressure", unitText: "kPa"),
        5000: Known(name: "analog", unitText: ""),
        10024: Known(name: "rpm", unitText: "rpm"),
        10025: Known(name: "throttle_pos", unitText: "%"),
        10026: Known(name: "coolant_temp", unitText: ".C"),
        10029: Known(name: "intake_temp", unitText: ".C"),
        10031: Known(name: "air_temp", unitText: ".C"),
        // The least certain of them: it was matched only as a constant equal to that column's.
        10040: Known(name: "vehicle_standards", unitText: ""),
        10065: Known(name: "relative_throttle_pos", unitText: "%"),
        10066: Known(name: "engine_oil_temp", unitText: ".C"),
    ]

    /// The CSV column a channel id is: its type's name, then where it is, then which of several it
    /// is — `brake_pressure_front`, `analog_2`. `nil` for a type that is not known, and for a known
    /// one at a position that is not: `brake_pressure` alone would pass for another channel.
    static func column(for id: Int) -> Known? {
        guard let decoded = RaceChronoChannelID(id), var column = known[decoded.type] else { return nil }
        if decoded.position != 0 {
            guard let word = RaceChronoChannelID.word(forPosition: decoded.position) else { return nil }
            column.name += "_\(word)"
        }
        if decoded.number != 0 { column.name += "_\(decoded.number)" }
        return column
    }
}
