import Foundation

/// The unit the Logbook writes a temperature in (#651): a session's air, the range a car's grip
/// was measured over. What is stored is always Celsius; this is how it is read and typed.
public enum TemperatureDisplayUnit: String, CaseIterable, Sendable, Hashable {
    case celsius = "C"
    case fahrenheit = "F"

    public var symbol: String {
        switch self {
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }

    /// The region's: what Language & Region gives for temperature, which a Mac lets its owner
    /// set apart from the rest of the measurement system.
    public static func regional(_ locale: Locale = .current) -> TemperatureDisplayUnit {
        UnitTemperature(forLocale: locale) == .fahrenheit ? .fahrenheit : .celsius
    }

    /// What the setting's text chooses: one of the two, or the region's while nothing is chosen.
    public static func chosen(_ setting: String, locale: Locale = .current) -> TemperatureDisplayUnit {
        TemperatureDisplayUnit(rawValue: setting) ?? regional(locale)
    }

    public func value(celsius: Double) -> Double {
        switch self {
        case .celsius: celsius
        case .fahrenheit: celsius * 9 / 5 + 32
        }
    }

    public func celsius(_ value: Double) -> Double {
        switch self {
        case .celsius: value
        case .fahrenheit: (value - 32) * 5 / 9
        }
    }

    /// "24 °C", "75 °F": to the whole degree.
    public func text(celsius: Double) -> String {
        "\(Int(value(celsius: celsius).rounded())) \(symbol)"
    }

    /// "15–25 °C", "59–77 °F".
    public func range(celsius low: Double, _ high: Double) -> String {
        "\(Int(value(celsius: low).rounded()))–\(Int(value(celsius: high).rounded())) \(symbol)"
    }

    /// What a field shows for a stored temperature: "24", "21.5", "70.7" — a tenth at most.
    public func fieldText(celsius: Double) -> String {
        let tenths = (value(celsius: celsius) * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }

    /// A field's text as Celsius; `nil` for text that is not a number. A comma is a decimal point.
    public func celsius(fromField text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")).map(celsius)
    }
}

/// The unit the Logbook writes a long distance in (#651): what a season was driven, how far away
/// the next nearest circuit is. Short distances — a braking point, a GPS error — are metres or
/// feet with the speed unit, as they were. What is stored is always metres.
public enum DistanceDisplayUnit: String, CaseIterable, Sendable, Hashable {
    case kilometres = "km"
    case miles = "mi"

    public var symbol: String { rawValue }

    /// Miles where the roads are signed in them, the US and the UK; kilometres everywhere else —
    /// as a speed's regional unit is chosen.
    public static func regional(_ locale: Locale = .current) -> DistanceDisplayUnit {
        locale.measurementSystem == .metric ? .kilometres : .miles
    }

    /// What the setting's text chooses: one of the two, or the region's while nothing is chosen.
    public static func chosen(_ setting: String, locale: Locale = .current) -> DistanceDisplayUnit {
        DistanceDisplayUnit(rawValue: setting) ?? regional(locale)
    }

    public func value(meters: Double) -> Double {
        switch self {
        case .kilometres: meters / 1000
        case .miles: meters / 1609.344
        }
    }

    /// "412 km", "256 mi": to the whole unit.
    public func text(meters: Double) -> String {
        "\(Int(value(meters: meters).rounded())) \(symbol)"
    }
}
