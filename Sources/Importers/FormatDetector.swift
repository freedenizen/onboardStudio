import Foundation
import TelemetryKit

/// Chooses the best importer for a file by asking every registered importer for its confidence.
public enum FormatDetector {
    public struct Candidate: Sendable {
        public let importer: any TelemetryImporter
        public let id: String
        public let displayName: String
        public let confidence: ImportConfidence
    }

    /// Every importer, in priority order for ties.
    public static let importers: [any TelemetryImporter] = [
        RaceRenderCSVImporter(),
        RaceChronoCSVImporter(),
        RCZImporter(),
        GPXImporter(),
        TCXImporter(),
        NMEAImporter(),
        VBOImporter(),
        FITImporter(),
        GoProImporter(),
        DJISRTImporter(),
        GenericCSVImporter(),
    ]

    /// The formats the importers read, by name, in the order they are tried: from the importers
    /// themselves, so a new one is named wherever the app says what it reads (#820).
    public static var formatNames: [String] { importers.map { type(of: $0).formatName } }

    /// Which files the app reads, in full, for an alert or a status line: "It reads RaceRender
    /// CSV, RaceChrono Pro CSV v3, …, and CSV from Harry's LapTimer, AIM or MoTeC i2." "Not a data
    /// file this app reads" said nothing of which ones it does.
    public static var formatsInFull: String {
        "It reads " + list(formatNames) + "."
    }

    /// The same, short enough for one line of the import report: the first `shown` names and how
    /// many more there are.
    public static func formatsInBrief(shown: Int = 3) -> String {
        let names = formatNames
        guard names.count > shown else { return "it reads " + list(names) }
        let rest = names.count - shown
        return "it reads " + names.prefix(shown).joined(separator: ", ") + " and \(rest) more"
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    public static func candidates(for url: URL) throws -> [Candidate] {
        let sniff = try FileSniff.sniff(url)
        return importers.compactMap { importer -> Candidate? in
            let type = type(of: importer)
            let confidence = type.confidence(for: sniff)
            guard confidence > .no else { return nil }
            return Candidate(importer: importer, id: type.id, displayName: type.displayName, confidence: confidence)
        }
        .sorted { $0.confidence > $1.confidence }
    }

    /// The most confident importer, or `nil` if nothing recognises the file.
    public static func detect(_ url: URL) throws -> Candidate? {
        try candidates(for: url).first
    }

    /// Detects the format and imports the file into a session.
    public static func importSession(at url: URL, options: SessionBuilder.Options = .init()) throws -> TelemetrySession
    {
        guard let candidate = try detect(url) else { throw ImportError.unrecognisedFormat }
        var session = try candidate.importer.importSession(at: url, options: options)
        if session.info.sourceFileName == nil { session.info.sourceFileName = url.lastPathComponent }
        return session
    }
}
