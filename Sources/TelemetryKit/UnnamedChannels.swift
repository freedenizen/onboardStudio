import Foundation

/// Channels a file had no name for: a car's channels, from its CAN bus or an OBD-II reader, known
/// only by the logger's own number, as a RaceChrono `.rcz` archive carries those whose number is
/// not understood (#111, #921). They bind to nothing until the driver says what
/// each is, and nothing said so: a project from such a session had a dead tachometer, a dead gear
/// readout and empty Throttle and Brake panels, with no word of why (#657).
public enum UnnamedChannels {
    /// Whether `role` is a channel named by a number alone.
    public static func isUnnamed(_ role: ChannelRole) -> Bool {
        number(of: role) != nil
    }

    /// The number a channel with no name is known by; `nil` for any other channel.
    static func number(of role: ChannelRole) -> String? {
        switch role {
        case .canbus(let id), .obd(let id): !id.isEmpty && id.allSatisfy(\.isNumber) ? id : nil
        default: nil
        }
    }

    /// How many of a session's channels have no name.
    public static func count(in session: TelemetrySession) -> Int {
        session.orderedChannels.filter { isUnnamed($0.role) }.count
    }

    /// Whether the session has a logger's accelerometer in its own axes and lacks lateral or
    /// longitudinal G: the G plot then has nothing, or only one axis, to draw until the axes are
    /// said to be those. Still true once one of the two is mapped, so the advice stays while the
    /// other is missing (#817).
    ///
    /// The axes are known here by the names a RaceChrono archive gives them. Judging them by their
    /// unit, as the column menu ranks them (`axisCandidates(in:)`), would also put this advice on
    /// every GoPro clip's data, whose camera accelerometer is in g and named `accel_x`…: a camera
    /// on a helmet is no help to a G plot, and the advice would send the user to map it.
    public static func hasOnlyRawAxes(_ session: TelemetrySession) -> Bool {
        let roles = session.orderedChannels.map(\.role)
        let raw = roles.contains { role in
            if case .aux(let name) = role { return rawAxisNames.contains(name) }
            return false
        }
        return raw && !(roles.contains(.lateralG) && roles.contains(.longitudinalG))
    }

    /// What a RaceChrono archive calls its logger's accelerometer axes (`RCZStream`).
    static let rawAxisNames: Set<String> = ["x_acc", "y_acc", "z_acc"]

    /// What the data file's inspector says, above Map Attributes…; `nil` when there is nothing to
    /// say. `namesInCSV` is for a file whose logger also exports the same session with names.
    /// `files` is what is read: one file, or a session's and its other loggers' (#936).
    public static func notice(
        unnamed: Int, rawAxes: Bool, namesInCSV: Bool, files: String = "this file"
    ) -> String? {
        guard unnamed > 0 || rawAxes else { return nil }
        var sentences: [String] = []
        if unnamed > 0 {
            let channels = unnamed == 1 ? "1 channel has" : "\(unnamed) channels have"
            sentences.append(
                "\(channels) no name in \(files), only the logger's number. Say which is the RPM, the "
                    + "throttle or the brake in Map Attributes, and the gauges that read them will draw.")
            if namesInCSV {
                sentences.append("RaceChrono's CSV export of the same session carries the names.")
            }
        }
        if rawAxes {
            sentences.append(
                "Its accelerometer is in the logger's own axes (x, y, z): map the two that point across and "
                    + "along the car to Lateral G and Longitudinal G for the G plot.")
        }
        return sentences.joined(separator: " ")
    }

    /// The notice for `session`.
    public static func notice(for session: TelemetrySession, namesInCSV: Bool) -> String? {
        notice(
            unnamed: count(in: session), rawAxes: hasOnlyRawAxes(session), namesInCSV: namesInCSV,
            files: session.joinedRoles.contains(where: isUnnamed) ? "this session’s files" : "this file")
    }

    /// The notice for `session`, saying that the CSV export carries the names when the file is a
    /// RaceChrono archive: what the data file's inspector and the attribute window both say (#755).
    public static func notice(for session: TelemetrySession) -> String? {
        notice(for: session, namesInCSV: isRaceChronoArchive(session))
    }

    /// Whether the session came from a RaceChrono archive, whose numbers are RaceChrono's own.
    static func isRaceChronoArchive(_ session: TelemetrySession) -> Bool {
        session.info.sourceFormat == "RaceChrono archive"
    }

    /// What tells a channel with no name apart where it is chosen (#755): its lowest and highest
    /// value in the file, in the file's own numbers, and how often it was sampled — "4,100 to
    /// 5,340 · 20 Hz", which is what `onboard probe` lists. Also for an accelerometer's own axis in
    /// g (#817). `nil` for a channel with a name, or one with no samples.
    public static func range(of channel: Channel, locale: Locale = .current) -> String? {
        // An accelerometer's own axis too (#817): which is gravity and which moves is half of
        // telling them apart.
        let isAxis = !channel.role.isStandard && channel.unit == .gForce
        guard isUnnamed(channel.role) || isAxis, let low = channel.minValue, let high = channel.maxValue else {
            return nil
        }
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).locale(locale)
        var text = "\(low.formatted(number)) to \(high.formatted(number))"
        if let rate = channel.sampleRate, rate.isFinite, rate > 0 {
            let hertz = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...3)).locale(locale)
            text += " · \(rate.formatted(hertz)) Hz"
        }
        return text
    }

    /// The range of every channel of `session` that has no name, by the column it was read from:
    /// what the attribute window's column menu shows beside each.
    public static func ranges(in session: TelemetrySession, locale: Locale = .current) -> [String: String] {
        session.orderedChannels.reduce(into: [:]) { ranges, channel in
            if let text = range(of: channel, locale: locale) { ranges[channel.name] = text }
        }
    }

    /// What a RaceChrono archive's numbers say of each channel with no name (#921), by the column it
    /// was read from: "type 4711, position 3", so that one kind of channel at four places on the car
    /// reads as a set. Only the numbers with something to say, and only an archive's: another
    /// logger's number is not put together that way.
    public static func numberDetails(in session: TelemetrySession) -> [String: String] {
        guard isRaceChronoArchive(session) else { return [:] }
        return session.orderedChannels.reduce(into: [:]) { details, channel in
            guard let id = number(of: channel.role).flatMap({ Int($0) }) else { return }
            details[channel.name] = RaceChronoChannelID(id)?.detail
        }
    }
}
