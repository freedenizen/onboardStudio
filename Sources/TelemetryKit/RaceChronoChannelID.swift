import Foundation

/// RaceChrono's own number for a channel, as a `.rcz` archive gives it (#921).
///
/// The archive holds no names, but the number is the same for one channel on every device and
/// says three things: what kind of channel it is, where on the car it is, and which of several it
/// is. Found by pairing archives with the CSV v3 export of the same session, whose
/// `brake_pressure_front` and `brake_pressure_rear` are one type at two positions, and whose
/// `analog_1` to `analog_3` are one type with three numbers. `RaceChronoChannelTypes` in Importers
/// has the types whose names are known.
public struct RaceChronoChannelID: Hashable, Sendable {
    /// What is measured: the low 15 bits.
    public let type: Int
    /// Where on the car: the next 5 bits. 0 is nowhere in particular, 1 the rear, 2 the front; the
    /// others have not been identified.
    public let position: Int
    /// Which of several alike: the bits from 20 up. 0 when there is only one.
    public let number: Int

    /// `nil` for a number RaceChrono would not write: an id is above zero.
    public init?(_ id: Int) {
        guard id > 0 else { return nil }
        type = id & 0x7FFF
        position = (id >> 15) & 0x1F
        number = id >> 20
    }

    /// The word for a position in a channel's name; `nil` for one that has not been identified, and
    /// for 0, which says nothing.
    public static func word(forPosition position: Int) -> String? {
        switch position {
        case 1: "rear"
        case 2: "front"
        default: nil
        }
    }

    /// What tells one channel of a type from the others, in words: "type 4711, position 3",
    /// "type 4711, front, number 2". `nil` for an id with neither a position nor a number, which
    /// its own digits already say in full.
    public var detail: String? {
        guard position != 0 || number != 0 else { return nil }
        var parts = ["type \(type)"]
        if position != 0 { parts.append(Self.word(forPosition: position) ?? "position \(position)") }
        if number != 0 { parts.append("number \(number)") }
        return parts.joined(separator: ", ")
    }
}
