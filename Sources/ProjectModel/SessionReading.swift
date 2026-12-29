import CryptoKit
import Foundation

/// Everything of the Logbook's that a session's file is read with (#935): what each attribute is read from, and
/// how the samples are worked on. Handed on whole, so that no reader takes the half it knows of and leaves the
/// other out; `LogbookMappings.reading(for:)` gives the one in force.
public struct SessionReading: Hashable, Sendable {
    public var mapping: AttributeMappingTable
    public var processing: DataProcessing

    /// The session's other loggers that are lined up with its file (#936), in the order they are kept: the channels its
    /// file does not have are read from them, through the same mapping and worked on alike.
    public var loggers: [LogbookEntry.SourceFile]

    /// None has a default: who wants the file without one of them says so.
    public init(mapping: AttributeMappingTable, processing: DataProcessing, loggers: [LogbookEntry.SourceFile]) {
        (self.mapping, self.processing, self.loggers) = (mapping, processing, loggers)
    }

    /// The session's own file alone, for what is only ever its own: where the car was, and its kept figures.
    public var withoutLoggers: SessionReading {
        SessionReading(mapping: mapping, processing: processing, loggers: [])
    }

    /// The file as the data says it is, with nothing of the Logbook's.
    public static let asInTheFile = SessionReading(
        mapping: AttributeMappingTable(), processing: DataProcessing(), loggers: [])

    /// Short text that is the same for two readings every kept figure is alike of, and empty for a file read as it
    /// is: the mapping's key as it was before there was more to say, and after it how the samples are worked on.
    /// Not the calculated fields: no figure is made of one, and a season is not read again for a new one. Nor the
    /// other loggers: every kept figure is of the session's own file (#936).
    public var figuresKey: String { mapping.readingKey + samplesKey }

    /// The same for two readings that give the same session, calculated fields, other loggers and all.
    public var key: String { figuresKey + processing.fieldsKey + loggersKey }

    /// The part of `key` that the other loggers are: which bytes, and where they lie. Their order is in it, as the
    /// first that has a channel gives it. Empty for none.
    public var loggersKey: String {
        loggers.map { "&\($0.contentHash.prefix(16))@\($0.lineUp?.offset ?? 0)" }.joined()
    }

    private var samplesKey: String {
        var settings = DataInputSettings()
        settings.takeProcessing(processing)
        settings.positionsAsRecorded = true
        return settings.samplesKey
    }
}

extension DataInputSettings {
    /// How this input's samples are worked on, as `SessionReading.figuresKey` has it: empty for an input that
    /// leaves them as recorded, and works out the speed and heading a file does not have.
    public var samplesKey: String {
        var parts: [String] = []
        if !deriveSpeedFromPosition { parts.append("speed") }
        if !deriveHeadingFromPosition { parts.append("heading") }
        let hertz = resampleHertz ?? 0
        if hertz > 0 { parts.append("hz\(hertz)") }
        if smoothingSeconds > 0 { parts.append("s\(smoothingSeconds)") }
        // Its laps are timed, its runs told apart or its GPS rated not as the Logbook would with the same settings.
        if !leavesPositionsAsRecorded, !readsAlikeAsRecorded { parts.append("positions") }
        return parts.isEmpty ? "" : "+" + parts.joined(separator: ",")
    }

    /// The part of `SessionReading.key` that its calculated fields are.
    public var fieldsKey: String { DataProcessing(calculatedFields: calculatedFields).fieldsKey }
}

extension DataProcessing {
    /// Empty for no calculated fields. Their order is in it, as one reads those before it.
    fileprivate var fieldsKey: String {
        guard !calculatedFields.isEmpty else { return "" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(calculatedFields) else { return "" }
        return "=" + SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

extension LogbookMappings {
    /// What the entry's file is read with now: every level of the mapping and of how the data is worked on, and the
    /// loggers lined up with it.
    public func reading(for entry: LogbookEntry) -> SessionReading {
        SessionReading(
            mapping: inForce(for: entry), processing: processing(for: entry), loggers: entry.linedUpFiles)
    }

    /// The sessions whose kept figures were read another way than the one in force now (`SessionReading.figuresKey`),
    /// each with the key of that one. One whose file could not be read with it is not among them.
    public func due(in entries: [LogbookEntry]) -> [UUID: String] {
        let keys = figuresKeys(of: entries)
        let due = entries.filter { entry in keys[entry.id].map(entry.needsReading(withMapping:)) ?? false }
        return Dictionary(due.map { ($0.id, keys[$0.id] ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    /// What is in force for each session, by its `key`. Taken before some sessions are read and again after, it
    /// says whether what was read is still what the Logbook would read.
    public func readingKeys(of entries: [LogbookEntry]) -> [UUID: String] { keys(of: entries, \.key) }

    /// The same by `figuresKey`: what the figures kept of each session are to be from.
    public func figuresKeys(of entries: [LogbookEntry]) -> [UUID: String] { keys(of: entries, \.figuresKey) }

    private func keys(of entries: [LogbookEntry], _ key: (SessionReading) -> String) -> [UUID: String] {
        // A season of one car asks for one reading, and working its key out is the slow part.
        var ofCars: [String: String] = [:]
        var keys: [UUID: String] = [:]
        for entry in entries {
            guard entry.ownMapping.isEmpty, entry.ownProcessing.isEmpty, entry.linedUpFiles.isEmpty else {
                keys[entry.id] = key(reading(for: entry))
                continue
            }
            let car = Self.key(entry.car)
            let ofCar = ofCars[car] ?? key(reading(for: entry))
            (ofCars[car], keys[entry.id]) = (ofCar, ofCar)
        }
        return keys
    }
}
