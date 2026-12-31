import Foundation
import Importers
import ProjectModel
import TelemetryKit

/// Turning a data input's settings into a `TelemetrySession`: the attribute mapping in force for
/// it, the options that mapping becomes, and the lap/sector geometry that goes with them.
extension ProjectCompiler {
    /// #111's chain for one data input (`Project.mappingResolver(for:allSessions:)`): the global mapping
    /// from preferences, the project's deviations from it, and this input's deviations from those — or
    /// its copy of the Logbook's, when it follows that (#933).
    ///
    /// The global level is read here rather than deeper down for the same reason `appSpeedUnit` is:
    /// it keeps everything below a pure function of what it is handed, which is what lets a test
    /// pin a mapping without touching the running app's settings.
    static func attributeMappings(
        for settings: DataInputSettings, in project: Project,
        global: AttributeMappingTable = AttributeMappingTable(
            json: UserDefaults.standard.value(for: Preferences.attributeMappings))
    ) -> AttributeMappingResolver {
        project.mappingResolver(for: settings, allSessions: global)
    }

    /// Reads a file by its settings alone, the attribute mapping in them included: a session of the
    /// Logbook, whose settings hold the whole chain in force for it (`LogbookMappings`), or a file on
    /// its own. A video's input has levels of its own above and below, and passes them.
    static func importData(at url: URL, settings: DataInputSettings) throws -> TelemetrySession {
        try importData(
            at: url, settings: settings, mappings: AttributeMappingResolver(input: settings.attributeMappings))
    }

    /// A file that follows its session's laps in the Logbook (#934) and has none of its own is timed by the start
    /// gate it recorded, as the Logbook times it: that comes with the file, so no line is copied for it.
    static func importData(
        at url: URL, settings: DataInputSettings, mappings: AttributeMappingResolver
    ) throws -> TelemetrySession {
        let session = try readData(
            at: url, settings: settings, mappings: mappings, isOtherLogger: settings.readsAsOtherLogger)
        guard settings.followsLogbookLaps, settings.lapLine == nil, session.laps.isEmpty else { return session }
        return FileTiming.byGate(of: session) { gate in
            var timed = settings
            timed.lapLine = gate
            return try? readData(at: url, settings: timed, mappings: mappings)
        }?.session ?? session
    }

    /// Another logger's file of a session (#936), through the session's mapping: a row that names a column it does not
    /// have says nothing of it.
    static func importOtherLogger(at url: URL, settings: DataInputSettings) throws -> TelemetrySession {
        try readData(
            at: url, settings: settings, mappings: AttributeMappingResolver(input: settings.attributeMappings),
            isOtherLogger: true)
    }

    private static func readData(
        at url: URL, settings: DataInputSettings, mappings: AttributeMappingResolver, isOtherLogger: Bool = false
    ) throws -> TelemetrySession {
        var overrides: [String: ChannelRole] = [:]
        for (column, identifier) in settings.roleOverrides {
            if let role = ChannelRole(identifier: identifier) { overrides[column] = role }
        }
        var options = SessionBuilder.Options(
            roleOverrides: overrides,
            unitOverrides: settings.unitOverrides.mapValues { TelemetryUnit(parsing: $0) },
            finishLine: settings.lapLine.map {
                FinishLine(
                    latitude: $0.latitude, longitude: $0.longitude, headingDegrees: $0.headingDegrees,
                    halfWidthMeters: $0.halfWidthMeters, headingToleranceDegrees: $0.headingToleranceDegrees)
            },
            runFinishLine: settings.lapLine == nil ? nil : settings.runFinishLine.map(finishLine(_:)),
            ignoreFirstCrossings: settings.lapLine?.ignoreFirstCrossings ?? 0,
            sectorMode: sectorMode(settings.sectors),
            cornerLabels: settings.cornerLabels,
            trimStart: settings.trim.start, trimEnd: settings.trim.end, legacyFirstLap: settings.legacyFirstLap)
        options.isOtherLogger = isOtherLogger
        options.read(through: mappings)
        options.takeProcessing(of: settings)
        options.turnNames = settings.turnNames
        options.turnsSetByHand = settings.turnsSetByHand
        keepEarlierReadings(of: settings, in: &options)
        var session: TelemetrySession
        if let importerID = settings.importerID {
            guard let importer = FormatDetector.importers.first(where: { type(of: $0).id == importerID }) else {
                throw ImportError.unrecognisedFormat
            }
            session = try importer.importSession(at: url, options: options)
        } else {
            session = try FormatDetector.importSession(at: url, options: options)
        }
        measurePerformance(of: &session, asked: settings.measuresPerformance)
        showSoundSpeed(of: &session, settings: settings)
        // What the user sent where, for Coaching to say whether Map Attributes can help (#818).
        session.mappedByUser = Set(options.sourceColumns.keys).union(overrides.values)
        // And what it was read with, for the figures the Logbook keeps of it (#931) and for who holds it (#935):
        // as `SessionReading` has them.
        session.mappingKey =
            mappings.folded.readingKey(roles: settings.roleOverrides, units: settings.unitOverrides)
            + settings.samplesKey
        session.readingKey = session.mappingKey + settings.fieldsKey
        return session
    }

    /// What an input of a project saved by an earlier build keeps reading as that build did.
    private static func keepEarlierReadings(of settings: DataInputSettings, in options: inout SessionBuilder.Options) {
        options.legacyCornersPerLap = settings.legacyCornersPerLap
        options.legacyCornersOnlyDropped = settings.legacyCornersOnlyDropped
        options.legacyExactDistances = settings.legacyExactDistances
        options.legacyNoGripNotes = settings.legacyNoGripNotes
        options.legacyGapAtReferenceEnd = settings.legacyGapAtReferenceEnd
        options.legacyMappedGUnchecked = settings.legacyMappedGUnchecked
        options.legacyGripUsedUnchecked = settings.legacyGripUsedUnchecked
        options.legacyGripTurnsAsRecorded = settings.legacyGripTurnsAsRecorded
        options.legacyNumberedChannels = settings.legacyNumberedChannels
        options.legacyFirstRecordingOnly = settings.legacyFirstRecordingOnly
        options.legacyLapsAcrossStops = settings.legacyLapsAcrossStops
    }

    /// Leaves the speed readings inside the stretches where the GPS was unsound out of what the
    /// project shows (#780), unless it was saved before that (`legacyUnsoundSpeedShown`). Speed,
    /// the speed against the best lap, and every calculated field worked out from either. The
    /// channels themselves are kept as the file has them.
    public static func showSoundSpeed(of session: inout TelemetrySession, settings: DataInputSettings) {
        guard !settings.legacyUnsoundSpeedShown else { return }
        session.leaveOutUnsound(
            of: speedRoles(calculatedFields: settings.calculatedFields),
            bridgingUpTo: max(settings.unsoundBridgeSeconds, 0))
    }

    /// The roles whose values come from speed: speed, the speed against the best lap, and the
    /// calculated fields that read either, or another such field.
    static func speedRoles(calculatedFields: [CalculatedFieldSpec]) -> [ChannelRole] {
        var identifiers: Set<String> = [ChannelRole.speed.identifier, ChannelRole.speedDelta.identifier]
        var roles: [ChannelRole] = [.speed, .speedDelta]
        let references = calculatedFields.map { field in
            (field.name, (try? TelemetryKit.Expression(field.expression))?.references ?? [])
        }
        // A field may read one defined after it, so go round until nothing more is added.
        var added = true
        while added {
            added = false
            for (name, reads) in references {
                let role = ChannelRole.aux(name)
                guard !identifiers.contains(role.identifier), reads.contains(where: identifiers.contains) else {
                    continue
                }
                identifiers.insert(role.identifier)
                roles.append(role)
                added = true
            }
        }
        return roles
    }

    // swiftlint:disable discouraged_optional_boolean
    /// Its standing starts and stops (#553), when the driver asked for them or the session has no
    /// laps and no runs.
    public static func measurePerformance(of session: inout TelemetrySession, asked: Bool?) {
        // swiftlint:enable discouraged_optional_boolean
        session.performance =
            PerformanceRuns.isMeasured(asked: asked, laps: session.laps) ? PerformanceRuns.measure(in: session) : nil
    }

    /// A project's line as the detectors want it.
    static func finishLine(_ spec: LapLineSpec) -> FinishLine { spec.finishLine }

    /// The project's sector settings as TelemetryKit understands them.
    static func sectorMode(_ spec: SectorSpec) -> SectorMode {
        switch spec.mode {
        case .equalDistance: .equalDistance(count: spec.count)
        case .cornerAware: .cornerAware(count: spec.count)
        case .manual:
            .manual(lines: spec.lines.map(\.finishLine))
        }
    }
}

extension SessionBuilder.Options {
    /// #111's chain collapsed into what the builder takes: for every attribute any level has an
    /// opinion about, the column it comes from and the unit to read it in. Rows naming an
    /// attribute this build does not recognise are skipped rather than guessed at.
    mutating func read(through mappings: AttributeMappingResolver) {
        for identifier in mappings.mappedRoles {
            guard let role = ChannelRole(identifier: identifier) else { continue }
            let mapping = mappings.resolved(identifier)
            if let source = mapping.source { sourceColumns[role] = source }
            if let unit = mapping.sourceUnit { sourceUnits[role] = TelemetryUnit(parsing: unit) }
            if mapping.reversed == true { reversedRoles.insert(role) }
        }
    }

    /// The same for one table that is the whole chain, as `SessionReading` has it.
    public mutating func read(through mapping: AttributeMappingTable) {
        read(through: AttributeMappingResolver(input: mapping))
    }

    /// The same with how the samples are worked on, as the Logbook reads a session (#935).
    public mutating func read(as reading: SessionReading) {
        read(through: reading.mapping)
        var settings = DataInputSettings()
        settings.takeProcessing(reading.processing)
        settings.positionsAsRecorded = true
        takeProcessing(of: settings)
    }

    /// How `settings` has the samples worked on.
    mutating func takeProcessing(of settings: DataInputSettings) {
        deriveSpeedFromPosition = settings.deriveSpeedFromPosition
        deriveHeadingFromPosition = settings.deriveHeadingFromPosition
        resampleHertz = settings.resampleHertz
        smoothingSeconds = settings.smoothingSeconds
        positionsAsRecorded = settings.leavesPositionsAsRecorded
        calculatedFields = settings.calculatedFields.map {
            CalculatedField(name: $0.name, expression: $0.expression, unit: $0.unit)
        }
    }
}
