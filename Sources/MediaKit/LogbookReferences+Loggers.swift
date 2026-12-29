import Foundation
import ProjectModel
import TelemetryKit

/// What a session of the Logbook has from its other loggers (#936).
extension LogbookReferences {
    /// Adds to `session`, the entry's own file as `reading` has it, the channels only its lined-up loggers have
    /// (`TelemetrySession.join(_:fields:)`). Each is read through the same mapping and with the same processing. One whose
    /// file is gone or cannot be read adds nothing: the session is no worse for it.
    public static func joinLoggers(of reading: SessionReading, to session: inout TelemetrySession) {
        guard !reading.loggers.isEmpty else { return }
        var settings = DataInputSettings(attributeMappings: reading.mapping)
        settings.takeProcessing(reading.processing)
        settings.positionsAsRecorded = true
        let (whole, fields) = (settings, settings.calculatedFields)
        // Worked out once, on the session with every channel there is.
        settings.calculatedFields = []
        var loggers: [(session: TelemetrySession, offset: Double)] = []
        for logger in reading.loggers {
            guard let lineUp = logger.lineUp else { continue }
            guard let url = logger.resolve() else {
                session.loggersNotFound.insert(logger.contentHash)
                continue
            }
            settings.importerID = logger.importerID
            guard let read = try? ProjectCompiler.importOtherLogger(at: url, settings: settings) else { continue }
            loggers.append((read, lineUp.offset))
        }
        session.join(
            loggers, fields: fields.map { CalculatedField(name: $0.name, expression: $0.expression, unit: $0.unit) })
        if session.leavesOutUnsoundSpeed { ProjectCompiler.showSoundSpeed(of: &session, settings: whole) }
        session.readingKey += reading.loggersKey
    }

    /// Whether the file of a logger that was not found when `session` was read as `reading` is there now. Nothing is
    /// mounted for it.
    public static func hasLoggerBack(_ session: TelemetrySession, of reading: SessionReading) -> Bool {
        reading.loggers.contains {
            session.loggersNotFound.contains($0.contentHash) && $0.resolve(mounting: false) != nil
        }
    }
}
