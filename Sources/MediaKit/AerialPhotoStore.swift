import CoreGraphics
import Foundation
import ImageIO
import ProjectModel
import RenderKit

/// What is kept of a circuit's aerial photo beside the picture (#918): where the picture lies, what it
/// was asked for, and where it came from. One with no picture says that there is none there.
public struct AerialPhotoRecord: Codable, Equatable, Sendable {
    /// The circuit's own key, without a configuration: they share the place.
    public var circuit: String
    /// The box that was asked for.
    public var asked: GeoBox
    /// The picture's file name beside the record; `nil` when nobody had a photo there.
    public var picture: String?
    /// What the picture covers, which can be a little more than was asked for.
    public var extent: GeoBox?
    public var width: Int?
    public var height: Int?
    /// `AerialPhotoSource.id`: whose photo it is, or who had none.
    public var source: String
    /// The newest year in the picture, when the service said.
    public var year: Int?
    public var fetched: Date
    /// The logbook's sessions added until then have had their laps held against the photo.
    public var sessionsThrough: Date?
    /// With no photo: the other sources that had none, by id, and when each was asked (#942).
    public var othersWithNone: [String: Date]?
    /// The sources that could not be asked, by id, and when that was last tried: with no photo, or with one of
    /// a part of the place alone, which one of these may have the whole of.
    public var unanswered: [String: Date]?
    /// With a photo of a part of the place: the sources that may have the whole and were not asked, or refused, for
    /// want of a key that works (#942).
    public var wantingKey: [String]?

    public init(
        circuit: String, asked: GeoBox, source: String = AerialPhotoSource.usgs.id, year: Int? = nil,
        fetched: Date = Date(), sessionsThrough: Date? = nil
    ) {
        self.circuit = circuit
        self.asked = asked
        self.source = source
        self.year = year
        self.fetched = fetched
        self.sessionsThrough = sessionsThrough
    }

    public var hasPhoto: Bool { picture != nil && extent != nil }

    /// When each source had no photo of the place; empty when there is one.
    private var none: [String: Date] {
        hasPhoto ? [:] : [source: fetched].merging(othersWithNone ?? [:]) { first, _ in first }
    }

    /// Whether the source `id` gave the photo, or the answer that it has none, that was fetched at `date`: either
    /// way it took what it was asked with.
    func hasAnswer(of id: String, at date: Date) -> Bool {
        hasPhoto ? source == id && fetched == date : none[id] == date
    }

    /// That a source has no photo there holds for 30 days; then it is asked about the place again. One that
    /// has not been asked, as a later build may bring, or did not answer, is asked at once. Where there is a
    /// photo of a part of the place, only one that did not answer is asked again, a day later, and one that wanted
    /// a key, which whoever asks has by then.
    public func shouldAsk(_ source: AerialPhotoSource, now: Date = Date()) -> Bool {
        if hasPhoto {
            if wantingKey?.contains(source.id) == true { return true }
            return unanswered?[source.id].map { now.timeIntervalSince($0) >= AerialPhotoLookup.tryAgainAfter } ?? false
        }
        return none[source.id].map { now.timeIntervalSince($0) >= AerialPhotoLookup.askAgainAfter } ?? true
    }

    /// Whether `source` answered that it has no photo there, and has not failed to answer since.
    public func hadNone(_ source: AerialPhotoSource) -> Bool {
        none[source.id] != nil && !didNotAnswer(source)
    }

    public func didNotAnswer(_ source: AerialPhotoSource) -> Bool { unanswered?[source.id] != nil }

    /// Makes this the record that `sources` had no photo at `date`, and with them those that `earlier` says
    /// had none before, and that `failed` did not answer. One that failed and had none less than 30 days ago
    /// still has none.
    mutating func noteNoPhoto(
        from sources: [String], failed: [String], at date: Date, after earlier: AerialPhotoRecord?
    ) {
        guard let first = sources.first else { return }
        (source, fetched) = (first, date)
        let now = Dictionary(sources.map { ($0, date) }, uniquingKeysWith: { first, _ in first })
        let others = now.merging(earlier?.none ?? [:]) { new, _ in new }.filter { $0.key != first }
        othersWithNone = others.isEmpty ? nil : others
        noteUnanswered(
            failed.filter { id in
                none[id].map { date.timeIntervalSince($0) >= AerialPhotoLookup.askAgainAfter } ?? true
            }, at: date)
    }

    mutating func noteUnanswered(_ sources: [String], at date: Date) {
        unanswered =
            sources.isEmpty ? nil : Dictionary(sources.map { ($0, date) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whose photo it is, as its licence wants it said: "USGS NAIP, 2022". A source only a later build knows
    /// is named by its id.
    public var credit: String {
        AerialPhotoSource.named(source)?.credit(year: year, fetched: fetched)
            ?? source + (year.map { ", \($0)" } ?? "")
    }
}

/// A circuit's kept photo, and where it lies: north up, linear in latitude and longitude.
public struct AerialPhoto: Sendable {
    public let record: AerialPhotoRecord
    public let extent: GeoBox
    public let background: MapBackground

    /// `image` over `extent`; `nil` when the picture has no size.
    public init?(record: AerialPhotoRecord, extent: GeoBox, image: CGImage) {
        guard image.width > 0, image.height > 0 else { return nil }
        self.record = record
        self.extent = extent
        background = MapBackground(covering: extent, image: image)
    }
}

/// The aerial photos kept for circuits (#918): in Application Support and not Caches, as Replay draws
/// them with no connection later. A circuit has one JSON record and, when there is a photo, one
/// picture, as the service sent it or put together from the pieces it did.
public struct AerialPhotoStore: Sendable {
    public let directory: URL

    /// Defaults to `~/Library/Application Support/OnboardStudio/Aerial`. Tests pass their own.
    public init(directory: URL? = nil) {
        self.directory =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "OnboardStudio/Aerial")
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "OnboardStudio/Aerial")
    }

    /// Every circuit's record, by its key. One that cannot be read, or whose picture is gone, is left
    /// out, as if the circuit had not been asked about.
    public func records() -> [String: AerialPhotoRecord] {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let records = files.filter { $0.pathExtension == "json" }.compactMap(Self.read(from:))
            .filter { !$0.hasPhoto || hasPicture(of: $0) }
        return Dictionary(records.map { ($0.circuit, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func record(for circuit: String) -> AerialPhotoRecord? {
        Self.read(from: recordURL(for: circuit)).flatMap { $0.circuit == circuit ? $0 : nil }
    }

    /// The circuit's photo; `nil` when there is none, or its picture is gone or cannot be read.
    public func photo(for circuit: String) -> AerialPhoto? {
        guard let record = record(for: circuit), let extent = record.extent,
            let picture = record.picture.map(pictureURL(named:)), let data = try? Data(contentsOf: picture),
            let image = Self.image(from: data)
        else { return nil }
        return AerialPhoto(record: record, extent: extent, image: image)
    }

    /// Whether the record's picture is still in the folder, for one somebody tidied away.
    public func hasPicture(of record: AerialPhotoRecord) -> Bool {
        record.hasPhoto
            && record.picture.map { FileManager.default.fileExists(atPath: pictureURL(named: $0).path) } == true
    }

    /// Keeps `picture` as the circuit's photo, in the place of any it had. The new picture has a name of
    /// its own and the record is written after it, so what is read at any moment belongs together.
    @discardableResult
    public func save(_ record: AerialPhotoRecord, picture: Data, extent: GeoBox) throws -> AerialPhotoRecord {
        // A company's satellite picture is for measuring on and never written anywhere (#942).
        guard AerialPhotoSource.named(record.source)?.measuringOnly == nil, let image = Self.image(from: picture) else {
            throw AerialPhotoLookup.Failure.unreadable
        }
        var kept = record
        let suffix = picture.starts(with: [0x89, 0x50]) ? "png" : "jpg"
        kept.picture = "\(TrackDefinition.slug(record.circuit))-\(UUID().uuidString.prefix(8)).\(suffix)"
        kept.extent = extent
        kept.width = image.width
        kept.height = image.height
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let name = kept.picture { try picture.write(to: pictureURL(named: name), options: .atomic) }
        try write(kept)
        return kept
    }

    /// Notes that there is no photo there. A photo the circuit already has is kept: it is still
    /// one of the place.
    @discardableResult
    public func saveNone(_ record: AerialPhotoRecord) throws -> AerialPhotoRecord {
        var kept = record
        if let earlier = self.record(for: record.circuit), hasPicture(of: earlier) {
            kept = earlier
            kept.asked = record.asked
            kept.sessionsThrough = record.sessionsThrough
        } else {
            kept.picture = nil
            kept.extent = nil
        }
        try write(kept)
        return kept
    }

    /// Notes that these sources did not answer when they were asked for more of the place than the circuit's photo
    /// shows; none, when all have now. The photo stays as it is.
    func noteUnanswered(
        _ sources: [String], wantingKey: [String]?, through sessions: Date?, at date: Date, for circuit: String
    ) throws -> AerialPhotoRecord {
        guard var record = record(for: circuit) else { throw AerialPhotoLookup.Failure.unreadable }
        record.noteUnanswered(sources, at: date)
        record.wantingKey = wantingKey
        record.sessionsThrough = sessions
        try write(record)
        return record
    }

    /// Notes that the sessions added until `date` have had their laps held against the photo.
    public func noteSessions(through date: Date, for circuit: String) throws {
        guard var record = record(for: circuit) else { return }
        record.sessionsThrough = max(date, record.sessionsThrough ?? date)
        try write(record)
    }

    private func write(_ record: AerialPhotoRecord) throws {
        let earlier = self.record(for: record.circuit)?.picture
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: recordURL(for: record.circuit), options: .atomic)
        if let earlier, earlier != record.picture {
            try? FileManager.default.removeItem(at: pictureURL(named: earlier))
        }
    }

    func recordURL(for circuit: String) -> URL { directory.appending(path: "\(TrackDefinition.slug(circuit)).json") }

    /// Only ever a file of this folder, whatever a record says.
    private func pictureURL(named name: String) -> URL {
        directory.appending(path: (name as NSString).lastPathComponent)
    }

    private static func read(from url: URL) -> AerialPhotoRecord? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AerialPhotoRecord.self, from: $0) }
    }

    static func image(from data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}
