import Foundation

/// The levels how a session's data is worked on is resolved through, from the one the Attributes window edits
/// (#935): what lets it say of each setting what is in force and where that comes from, as
/// `AttributeMappingChain` does of a mapping's row.
public struct ProcessingChain: Hashable, Sendable {
    public typealias Origin = AttributeMappingChain.Origin

    public struct Level: Hashable, Sendable {
        public var origin: Origin
        public var processing: DataProcessing

        public init(_ origin: Origin, _ processing: DataProcessing) {
            self.origin = origin
            self.processing = processing
        }
    }

    /// What the level being edited sets itself.
    public var own: DataProcessing
    /// The levels it follows, nearest first.
    public var above: [Level]
    /// Whether the level has the settings at all: for all sessions there are the calculated fields alone.
    public var hasSettings: Bool

    public init(own: DataProcessing, above: [Level] = [], hasSettings: Bool = true) {
        self.own = own
        self.above = above
        self.hasSettings = hasSettings
    }

    /// What the levels above say of a setting, and which of them does; `nil` when none does.
    public func inherited(_ setting: ProcessingSetting) -> (value: Double, origin: Origin)? {
        for level in above {
            if let value = setting.value(in: level.processing) { return (value, level.origin) }
        }
        return nil
    }

    /// What the setting is without anything set here: what *Automatic* stands for.
    public func automatic(_ setting: ProcessingSetting) -> Double { inherited(setting)?.value ?? setting.usual }

    /// The value in force and where it comes from: "0.5 s · from this car", "Off · set here, over 0.5 s from
    /// this car", "As recorded · by default".
    public func summary(of setting: ProcessingSetting) -> String {
        let above = inherited(setting)
        if let own = setting.value(in: own) {
            let over = above.map { ", over \(setting.name(of: $0.value)) \($0.origin.phrase)" } ?? ""
            return "\(setting.name(of: own)) · \(Origin.here.phrase)\(over)"
        }
        guard let above else { return "\(setting.name(of: setting.usual)) · by default" }
        return "\(setting.name(of: above.value)) · \(above.origin.phrase)"
    }

    // MARK: - Calculated fields

    /// A field in force at the level being edited.
    public struct Field: Hashable, Sendable {
        public var spec: CalculatedFieldSpec
        public var origin: Origin
        /// The field of a level above that this one is in force instead of.
        public var replaced: Replaced?
    }

    public struct Replaced: Hashable, Sendable {
        public var spec: CalculatedFieldSpec
        public var origin: Origin

        /// "Replaces the one from this car: speed * 3.6 (km/h)".
        public var sentence: String { "Replaces the one \(origin.phrase): \(spec.formula)" }
    }

    /// The fields in force: the level's own, as it lists them, then those it follows, nearest level first. One
    /// that is replaced is not in force, and is told of by the one that replaces it.
    public var fields: [Field] {
        let own = own.calculatedFields.map { Field(spec: $0, origin: .here, replaced: replaced(byNamed: $0.name)) }
        var names = Set(own.map(\.spec.name))
        var followed: [Field] = []
        for (index, level) in above.enumerated() {
            for spec in level.processing.calculatedFields where !names.contains(spec.name) {
                followed.append(
                    Field(
                        spec: spec, origin: level.origin, replaced: Self.replaced(spec.name, above.dropFirst(index + 1))
                    ))
            }
            names.formUnion(level.processing.calculatedFields.map(\.name))
        }
        return own + followed
    }

    /// The field a level above has by this name, which one of the same name here would replace.
    public func replaced(byNamed name: String) -> Replaced? { Self.replaced(name, above[...]) }

    private static func replaced(_ name: String, _ levels: ArraySlice<Level>) -> Replaced? {
        for level in levels {
            if let spec = level.processing.calculatedFields.last(where: { $0.name == name }) {
                return Replaced(spec: spec, origin: level.origin)
            }
        }
        return nil
    }
}

extension CalculatedFieldSpec {
    /// The expression with its unit: "speed * 3.6 (km/h)".
    public var formula: String { unit.isEmpty ? expression : "\(expression) (\(unit))" }
}

extension LogbookMappings {
    /// The levels as seen from the one `scope` edits. `session` is the session's own, empty with none on show;
    /// `car` is empty for a session with no car.
    public func processingChain(
        editing scope: AttributeMappingScope, session: DataProcessing, car: String
    ) -> ProcessingChain {
        let ofCar = car.isEmpty ? DataProcessing() : ownProcessing(ofCar: car)
        let all = ProcessingChain.Level(.allSessions, fieldsOfAll)
        switch scope {
        case .session: return ProcessingChain(own: session, above: (car.isEmpty ? [] : [.init(.car, ofCar)]) + [all])
        case .car: return ProcessingChain(own: ofCar, above: [all])
        case .global, .project, .input: return ProcessingChain(own: fieldsOfAll, hasSettings: false)
        }
    }
}

// MARK: - The settings

/// One of the settings a car or a session has of how its data is worked on (#935), as a number: 0 is off or as
/// recorded, which is a thing to say, and `nil` says nothing.
public enum ProcessingSetting: String, CaseIterable, Identifiable, Sendable {
    case speed, heading, resampling, smoothing

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .speed: "Speed from GPS"
        case .heading: "Heading from GPS"
        case .resampling: "Resampling"
        case .smoothing: "Smoothing"
        }
    }

    public var explanation: String {
        switch self {
        case .speed: "Whether speed is worked out from the positions when the file has none of its own"
        case .heading:
            "Whether the direction of travel is worked out from the positions when the file has none of its own"
        case .resampling: "Reads the channels at one steady rate instead of the logger’s own"
        case .smoothing:
            "Averages each channel over this long: a longer time calms a jumpy trace, and flattens its peaks"
        }
    }

    /// What a file is read with where no level says anything: `DataInputSettings.takeProcessing(_:)`.
    public var usual: Double {
        let usual = DataInputSettings()
        return switch self {
        case .speed: usual.deriveSpeedFromPosition ? 1 : 0
        case .heading: usual.deriveHeadingFromPosition ? 1 : 0
        case .resampling: usual.resampleHertz ?? 0
        case .smoothing: usual.smoothingSeconds
        }
    }

    /// What a pop-up offers, with `current` among them when it is another: an imported garage, or a video, can
    /// have any.
    public func choices(with current: Double?) -> [Double] {
        let offered: [Double] =
            switch self {
            case .speed, .heading: [1, 0]
            case .resampling: [0, 10, 25, 50]
            case .smoothing: [0] + (1...10).map { Double($0) / 10 } + [1.5, 2, 3]
            }
        guard let current, !offered.contains(current) else { return offered }
        return (offered + [current]).sorted()
    }

    public func name(of value: Double) -> String {
        switch self {
        case .speed, .heading: value == 0 ? "Never" : "When the file has none"
        case .resampling: value == 0 ? "As recorded" : "\(Self.number(value)) Hz"
        case .smoothing: value == 0 ? "Off" : "\(Self.number(value)) s"
        }
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }

    /// What `processing` sets it to; `nil` when it does not.
    public func value(in processing: DataProcessing) -> Double? {
        switch self {
        case .speed: processing.deriveSpeedFromPosition.map { $0 ? 1 : 0 }
        case .heading: processing.deriveHeadingFromPosition.map { $0 ? 1 : 0 }
        case .resampling: processing.resampleHertz
        case .smoothing: processing.smoothingSeconds
        }
    }

    /// `processing` with it set to `value`, or following the level above for `nil`.
    public func setting(_ value: Double?, in processing: DataProcessing) -> DataProcessing {
        var processing = processing
        switch self {
        case .speed: processing.deriveSpeedFromPosition = value.map { $0 != 0 }
        case .heading: processing.deriveHeadingFromPosition = value.map { $0 != 0 }
        case .resampling: processing.resampleHertz = value
        case .smoothing: processing.smoothingSeconds = value
        }
        return processing
    }
}
