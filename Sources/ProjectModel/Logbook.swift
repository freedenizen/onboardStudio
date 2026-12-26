import Foundation
import TelemetryKit

/// One session in the logbook (#345): which file it is, where and when it was driven, what was
/// driven, and its laps — the numbers without the samples, so a season is small and reads fast.
public struct LogbookEntry: Identifiable, Hashable, Codable, Sendable {
    /// The data file: its path when it was added, a bookmark that follows a move, and a hash of
    /// its bytes so the same file is never entered twice.
    public struct SourceFile: Hashable, Codable, Sendable {
        public var path: String
        public var bookmark: Data?
        /// SHA-256 of the file's bytes, hex.
        public var contentHash: String
        public var byteCount: Int
        public var importerID: String

        public init(path: String, bookmark: Data? = nil, contentHash: String, byteCount: Int, importerID: String) {
            self.path = path
            self.bookmark = bookmark
            self.contentHash = contentHash
            self.byteCount = byteCount
            self.importerID = importerID
        }
    }

    public struct LapRecord: Hashable, Codable, Sendable {
        public var number: Int
        public var seconds: Double?
        public var isComplete: Bool
        /// Cones the run knocked over (#552), each adding the day's penalty to its time.
        public var cones: Int
        /// The driver says the run went off course: a DNF, though it crossed the finish.
        public var offCourse: Bool
        /// Seconds in each of the session's sectors (#557), `nil` where the lap did not time one;
        /// empty when the session has no sectors, or before they were read.
        public var sectors: [Double?]
        /// The fastest and slowest the lap went (#557), m/s.
        public var topSpeed: Double?
        public var minSpeed: Double?
        /// Why the driver said the lap does not count (#554), from the entry's `lapMarks` as the
        /// laps were last read; `nil` for a lap that counts.
        public var notCounted: LapMark.Reason?

        public init(
            number: Int, seconds: Double?, isComplete: Bool, cones: Int = 0, offCourse: Bool = false,
            sectors: [Double?] = [], topSpeed: Double? = nil, minSpeed: Double? = nil, notCounted: LapMark.Reason? = nil
        ) {
            self.number = number
            self.seconds = seconds
            self.isComplete = isComplete
            self.cones = cones
            self.offCourse = offCourse
            self.sectors = sectors
            self.topSpeed = topSpeed
            self.minSpeed = minSpeed
            self.notCounted = notCounted
        }

        /// Whether the lap counts towards the best, the optimal, the consistency and the Trends.
        public var counts: Bool { notCounted == nil }

        /// Never reached the finish, or went off course on the way: a run with no time to count.
        public var isDNF: Bool { !isComplete || offCourse }

        /// The run's time as it counts: what the clock read plus `perCone` for each cone; `nil`
        /// for a DNF.
        public func officialSeconds(perCone: Double) -> Double? {
            guard !isDNF, let seconds else { return nil }
            return seconds + Double(cones) * perCone
        }
    }

    /// A project made from the session, so the entry can lead back to the work.
    public struct ProjectLink: Hashable, Codable, Sendable {
        public var path: String
        public var name: String

        public init(path: String, name: String) {
            self.path = path
            self.name = name
        }
    }

    public var id: UUID
    public var file: SourceFile
    /// Wikidata id of the circuit when recognised; the layout, when the file names one.
    public var circuitID: String?
    public var trackName: String?
    /// Which of the circuit's configurations was driven (#549): "Club Course"; `nil` for its
    /// unnamed configuration, which is every session added before configurations existed.
    public var configuration: String?
    /// When the session was recorded, from the file; `nil` when the file does not say.
    public var date: Date?
    public var car: String
    public var driver: String
    public var laps: [LapRecord]
    public var bestLap: Double?
    public var bestLapNumber: Int?
    public var optimalLap: Double?
    public var fastestRollingLap: Double?
    /// m/s.
    public var topSpeed: Double?
    /// Metres driven in the session, when the file recorded a distance (#355).
    public var distanceMeters: Double?
    public var notes: String
    public var tags: [String]
    /// Weather, track, temperature, tyres and setup (#348); empty until the driver fills it in.
    public var conditions: SessionConditions
    public var projects: [ProjectLink]
    /// The session's other loggers (#841): files of the same drive that are not sessions of their
    /// own — an ECU's or a CAN logger's log beside the GPS logger's `file`. Each is found by its
    /// bytes, as `file` is, and follows a move by its bookmark; none of them adds laps, a best,
    /// grip or a session to any count. Absent before #841, as none: every entry had one file.
    public var furtherFiles: [SourceFile] = []
    /// The videos exported from projects made from it (#349).
    public var exports: [ProjectLink]
    /// The corners of the best lap as read when the session was entered (#353).
    public var corners: [CornerRecord]
    /// Which measurement read `corners` (#438): below `LogbookEntry.cornerMeasurement`, they were
    /// read by a build since corrected, and Trends offers to read them again.
    public var cornerMeasurement: Int
    /// Which reading produced `laps` and what is worked out from them (#498): below
    /// `LogbookEntry.lapMeasurement`, the file was read by a build since corrected, and the Logbook
    /// offers to read it again.
    public var lapMeasurement: Int
    /// Which reading put the sector times and speeds on `laps` (#557); 0 before they were read.
    public var splitsMeasurement: Int
    /// How far the file's positions can be trusted (#555), and which reading said so (0: not yet).
    public var gps: GPSQuality?
    public var gpsMeasurement: Int
    /// The grip the session showed (#558), and which reading said so (0: not yet).
    public var grip: GripRecord?
    public var gripMeasurement: Int
    /// Which reading put `topSpeed`, `distanceMeters` and the laps' speeds on the entry (#753); 0
    /// before they were read around the stretches its GPS cannot be trusted in.
    public var figuresMeasurement: Int
    /// The track day the session belongs to (#392); `nil` only until `Logbook.ensureDays` runs.
    public var trackDayID: UUID?
    /// How long the file runs, from its first sample to its last (#392), so a clip can be matched
    /// to it by clock without reading the file again.
    public var durationSeconds: Double?
    /// What the Coaching window last read of this session with no project (#396): the lap, the
    /// reference, the alignment. Its `dataInputID` is the entry's own id.
    public var coaching: CoachingSettings?
    /// The start and finish its file is timed in runs between (#552); `nil` for a circuit's laps.
    public var runLines: RunLines?
    /// The course the runs were driven on (#552), which its personal bests and Trends are kept for.
    public var course: CourseTag?
    /// The best run's path, every few metres, to tell whether another session's runs were on the
    /// same course. Empty for laps.
    public var coursePath: [CoursePoint] = []
    // swiftlint:disable discouraged_optional_boolean
    /// Whether its standing starts and stops are measured (#553). `nil` is automatic: measured when
    /// the session has no laps and no runs, so a track day is not measured unless asked.
    public var measuresPerformance: Bool?
    // swiftlint:enable discouraged_optional_boolean
    /// Its standing starts and stops — 0–60, the quarter mile, 60–0 — as the numbers, read with
    /// its laps; `nil` when it is not measured.
    public var performance: PerformanceRuns.Result?
    /// Seconds a cone adds to a run (#552), as its track day says; `nil` is the usual 2 s.
    public var penaltyPerCone: Double?
    /// Laps the driver said do not count (#554), pinned to a moment inside each in the file's own
    /// time. The best, optimal and rolling laps, the corners and the consistency are read without
    /// them. Absent before #554, as no marks: every lap counted.
    public var lapMarks: [LapMark] = []
    /// The laps the optimal lap is spliced from, in lap order (#554); empty until the laps are
    /// read by a build that keeps them.
    public var optimalSources: [Int] = []
    /// When its weather was looked up (#560), whatever the record had; `nil` until then, so a
    /// session is looked up once and not again on every launch.
    public var weatherLookedUp: Date?
    /// What each attribute is read from, in and as, for this session alone (#931); `nil` when nothing is
    /// set for it, which an entry from before says by leaving it out. Read it as `ownMapping`.
    public var attributeMappings: AttributeMappingTable?
    /// The mapping its kept figures were read with, by `AttributeMappingTable.readingKey` (#931); `nil`
    /// for none, and for an entry from before it was kept.
    public var figuresMappingKey: String?
    /// The mapping its file was last tried with and could not be read, so it is not tried again until
    /// another is in force; empty for none.
    public var unreadMappingKey: String?
    /// Set while the figures of its laps are from another mapping than `figuresMappingKey` says of the
    /// rest, its laps not having been found again; `nil` when all are from the same.
    public var lapFiguresBehind: LapFiguresBehind?
    /// What timed `laps` (#934); `nil` when not noted, as in every entry from before, and for runs.
    public var lapTiming: SessionTiming?
    /// Its circuit's start/finish line as it was when it last gave this session no laps (#934): it is not offered to
    /// be timed by that one again, and is by another. `nil` in every entry from before.
    public var circuitLineTried: LapLineSpec?
    public var added: Date
    /// The date of the track day the session is on, filled in when the logbook reads the entry
    /// and never written to its file (#656). What `when` falls back on for a session whose file
    /// gives no date: it was driven on the day it is on, not on the day it was added.
    public var dayDate: Date?
    public var modified: Date

    public init(
        id: UUID = UUID(), file: SourceFile, circuitID: String? = nil, trackName: String? = nil, date: Date? = nil,
        car: String = "", driver: String = "", laps: [LapRecord] = [], bestLap: Double? = nil,
        bestLapNumber: Int? = nil, optimalLap: Double? = nil, fastestRollingLap: Double? = nil,
        topSpeed: Double? = nil, distanceMeters: Double? = nil, notes: String = "", tags: [String] = [],
        conditions: SessionConditions = SessionConditions(), projects: [ProjectLink] = [], exports: [ProjectLink] = [],
        corners: [CornerRecord] = [], trackDayID: UUID? = nil, durationSeconds: Double? = nil,
        coaching: CoachingSettings? = nil, added: Date = Date(), modified: Date = Date()
    ) {
        self.id = id
        self.file = file
        self.circuitID = circuitID
        self.trackName = trackName
        self.date = date
        self.car = car
        self.driver = driver
        self.laps = laps
        self.bestLap = bestLap
        self.bestLapNumber = bestLapNumber
        self.optimalLap = optimalLap
        self.fastestRollingLap = fastestRollingLap
        self.topSpeed = topSpeed
        self.distanceMeters = distanceMeters
        self.notes = notes
        self.tags = tags
        self.conditions = conditions
        self.projects = projects
        self.exports = exports
        self.corners = corners
        self.cornerMeasurement = Self.cornerMeasurement
        self.lapMeasurement = Self.lapMeasurement
        self.splitsMeasurement = 0
        self.gpsMeasurement = 0
        self.gripMeasurement = 0
        self.figuresMeasurement = 0
        self.trackDayID = trackDayID
        self.durationSeconds = durationSeconds
        self.coaching = coaching
        self.added = added
        self.modified = modified
    }

    public var completeLapCount: Int { laps.filter(\.isComplete).count }

    /// Whether its file is timed in runs of a point-to-point course (#552) rather than laps.
    public var isRuns: Bool { runLines != nil }

    /// "Sonoma", else the file's track name, else the file's name.
    /// "Lot 4 – Course of 12 Oct 2026" for runs (#552), the circuit's name for laps.
    public var title: String {
        guard let course else { return venueTitle }
        // A car park nobody named is its course.
        guard circuitID != nil || !(trackName ?? "").trimmingCharacters(in: .whitespaces).isEmpty else {
            return course.name
        }
        return venueTitle + " – " + course.name
    }

    /// Where it was driven, without the course: the circuit, the track name the file gives, or the
    /// file's own name.
    public var venueTitle: String {
        if let circuitID, let circuit = CircuitCatalog.circuit(id: circuitID) { return circuit.name }
        if let trackName, !trackName.isEmpty { return trackName }
        return URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent
    }

    /// The circuit and the configuration driven: "Sonoma Raceway — Club Course" (#549).
    public var circuitTitle: String { CircuitKey.title(title, configuration: configuration) }

    /// The circuit the entry names, for a list's Circuit column; empty when it names none (#667).
    /// `circuitTitle` falls back to the file's name there: that is what to call the session, not
    /// where it was driven, and the sidebar files the same session under "No circuit" (#455).
    public var namedCircuit: String {
        course == nil && LogbookFilter.venueKey(of: self).isEmpty ? "" : circuitTitle
    }

    /// The file, wherever it is now: the bookmark first, the path when the bookmark fails.
    /// `mounting` as in `ClipRecord.resolveFile(mounting:)`.
    public func resolveFile(mounting: Bool = true) -> URL? { file.resolve(mounting: mounting) }

    /// Whether a project's data input, whose file is at `url`, is this session (#462). The input
    /// remembers the entry it came from (`DataInputSettings.logbookEntryID`); one that remembers
    /// none — the project entered nothing in the logbook, or has not finished loading — is the
    /// session when its file is the entry's.
    public func isSession(of input: Input, at url: URL) -> Bool {
        guard let settings = input.dataSettings else { return false }
        if let remembered = settings.logbookEntryID { return remembered == id }
        let own = resolveFile() ?? URL(fileURLWithPath: file.path)
        return own.resolvingSymlinksInPath().standardizedFileURL.path
            == url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private enum CodingKeys: String, CodingKey {
        case id, file, circuitID, trackName, configuration, date, car, driver, laps, bestLap, bestLapNumber, optimalLap
        case fastestRollingLap, topSpeed, distanceMeters, notes, tags, conditions, projects, exports, corners
        case cornerMeasurement, lapMeasurement, splitsMeasurement, trackDayID, durationSeconds, coaching, added,
            modified
        case runLines, course, coursePath, penaltyPerCone, measuresPerformance, performance
        case lapMarks, optimalSources, gps, gpsMeasurement, grip, gripMeasurement
        case weatherLookedUp, figuresMeasurement, furtherFiles
        case attributeMappings, figuresMappingKey, unreadMappingKey, lapFiguresBehind, lapTiming, circuitLineTried
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        file = try c.decode(SourceFile.self, forKey: .file)
        circuitID = try c.decodeIfPresent(String.self, forKey: .circuitID)
        trackName = try c.decodeIfPresent(String.self, forKey: .trackName)
        configuration = try c.decodeIfPresent(String.self, forKey: .configuration)
        date = try c.decodeIfPresent(Date.self, forKey: .date)
        car = try c.decodeIfPresent(String.self, forKey: .car) ?? ""
        driver = try c.decodeIfPresent(String.self, forKey: .driver) ?? ""
        laps = try c.decodeIfPresent([LapRecord].self, forKey: .laps) ?? []
        bestLap = try c.decodeIfPresent(Double.self, forKey: .bestLap)
        bestLapNumber = try c.decodeIfPresent(Int.self, forKey: .bestLapNumber)
        optimalLap = try c.decodeIfPresent(Double.self, forKey: .optimalLap)
        fastestRollingLap = try c.decodeIfPresent(Double.self, forKey: .fastestRollingLap)
        topSpeed = try c.decodeIfPresent(Double.self, forKey: .topSpeed)
        distanceMeters = try c.decodeIfPresent(Double.self, forKey: .distanceMeters)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        conditions = try c.decodeIfPresent(SessionConditions.self, forKey: .conditions) ?? SessionConditions()
        projects = try c.decodeIfPresent([ProjectLink].self, forKey: .projects) ?? []
        exports = try c.decodeIfPresent([ProjectLink].self, forKey: .exports) ?? []
        corners = try c.decodeIfPresent([CornerRecord].self, forKey: .corners) ?? []
        // Absent in entries written before #438: their corners came from the first measurement.
        cornerMeasurement = try c.decodeIfPresent(Int.self, forKey: .cornerMeasurement) ?? 1
        // Absent in entries written before #498: their laps came from the first reading.
        lapMeasurement = try c.decodeIfPresent(Int.self, forKey: .lapMeasurement) ?? 1
        // Absent before #557: the laps were read without their sectors and speeds.
        splitsMeasurement = try c.decodeIfPresent(Int.self, forKey: .splitsMeasurement) ?? 0
        // Absent before #555: the positions were never judged.
        gps = try? c.decodeIfPresent(GPSQuality.self, forKey: .gps)
        gpsMeasurement = try c.decodeIfPresent(Int.self, forKey: .gpsMeasurement) ?? 0
        // Absent before #558: the grip was never read.
        grip = try? c.decodeIfPresent(GripRecord.self, forKey: .grip)
        gripMeasurement = try c.decodeIfPresent(Int.self, forKey: .gripMeasurement) ?? 0
        figuresMeasurement = try c.decodeIfPresent(Int.self, forKey: .figuresMeasurement) ?? 0
        trackDayID = try c.decodeIfPresent(UUID.self, forKey: .trackDayID)
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        coaching = try? c.decodeIfPresent(CoachingSettings.self, forKey: .coaching)
        // Absent before runs (#552): every such session was read as laps.
        runLines = try c.decodeIfPresent(RunLines.self, forKey: .runLines)
        course = try c.decodeIfPresent(CourseTag.self, forKey: .course)
        coursePath = try c.decodeIfPresent([CoursePoint].self, forKey: .coursePath) ?? []
        // Absent before performance runs (#553): read again, a lapless session gains them.
        measuresPerformance = try c.decodeIfPresent(Bool.self, forKey: .measuresPerformance)
        performance = try? c.decodeIfPresent(PerformanceRuns.Result.self, forKey: .performance)
        penaltyPerCone = try c.decodeIfPresent(Double.self, forKey: .penaltyPerCone)
        lapMarks = try c.decodeIfPresent([LapMark].self, forKey: .lapMarks) ?? []
        optimalSources = try c.decodeIfPresent([Int].self, forKey: .optimalSources) ?? []
        weatherLookedUp = try c.decodeIfPresent(Date.self, forKey: .weatherLookedUp)
        // Absent before #841: the entry had its one file.
        furtherFiles = try c.decodeIfPresent([SourceFile].self, forKey: .furtherFiles) ?? []
        // Absent before #931, and whenever nothing is set for the session itself; an empty one is the same.
        attributeMappings = try c.decodeIfPresent(AttributeMappingTable.self, forKey: .attributeMappings)
            .flatMap { $0.isEmpty ? nil : $0 }
        figuresMappingKey = try c.decodeIfPresent(String.self, forKey: .figuresMappingKey)
        unreadMappingKey = try c.decodeIfPresent(String.self, forKey: .unreadMappingKey)
        lapFiguresBehind = try c.decodeIfPresent(LapFiguresBehind.self, forKey: .lapFiguresBehind)
        // One this build cannot read says no more than one that is absent.
        lapTiming = try? c.decodeIfPresent(SessionTiming.self, forKey: .lapTiming)
        circuitLineTried = try? c.decodeIfPresent(LapLineSpec.self, forKey: .circuitLineTried)
        added = try c.decodeIfPresent(Date.self, forKey: .added) ?? Date(timeIntervalSince1970: 0)
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? added
    }
}

/// The logbook on disk: one `.onboardsession` JSON file per entry and a `garage.json`, in
/// `~/Library/Application Support/OnboardStudio/Logbook` beside the track library — separate
/// files, as the tracks are, so a season can be copied, backed up or handed over as files.
/// Local only: nothing is uploaded.
public struct Logbook: Sendable {
    public static let fileExtension = "onboardsession"
    public static let garageFileName = "garage.json"

    public let directory: URL

    /// Defaults to the Application Support folder. Tests pass their own.
    public init(directory: URL? = nil) {
        self.directory =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "OnboardStudio/Logbook")
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "OnboardStudio/Logbook")
    }

    public func url(for id: UUID) -> URL { directory.appending(path: "\(id.uuidString).\(Self.fileExtension)") }

    /// Every entry, newest session first (undated last). Unreadable files are skipped.
    public func entries() -> [LogbookEntry] {
        let contents =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let dayDates = Dictionary(days().map { ($0.id, $0.date) }) { first, _ in first }
        return
            contents
            .filter { $0.pathExtension == Self.fileExtension }
            .compactMap { try? Self.read(from: $0) }
            .map { entry in
                var entry = entry
                entry.dayDate = entry.trackDayID.flatMap { dayDates[$0] }
                return entry
            }
            // By its own date, the undated last. By its day's date (#686) an undated session led
            // every list that follows this order, and stood at the foot of the table (#693).
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    public func entry(id: UUID) -> LogbookEntry? {
        guard var entry = try? Self.read(from: url(for: id)) else { return nil }
        entry.dayDate = entry.trackDayID.flatMap { day(id: $0) }?.date
        return entry
    }

    /// The entry made from a file with these bytes, if any: how the same file is never added twice.
    /// A session's other logger (#841) is found too, as the session it belongs to, so it is not
    /// entered again as a session of its own.
    public func entry(forContentHash hash: String) -> LogbookEntry? {
        let all = entries()
        return all.first { $0.file.contentHash == hash }
            ?? all.first { $0.furtherFiles.contains { $0.contentHash == hash } }
    }

    /// Writes the entry, stamping `modified` with now — unless `keepingModified`, for an entry
    /// arriving from elsewhere whose own date is the truth (#350).
    public func save(_ entry: LogbookEntry, keepingModified: Bool = false) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var stamped = entry
        if !keepingModified { stamped.modified = Date() }
        try Self.write(stamped, to: url(for: entry.id))
    }

    public func remove(id: UUID) throws {
        let file = url(for: id)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    // MARK: - The garage

    public func cars() -> [Car] { carsIfReadable() ?? [] }

    /// The cars, none when there is no garage yet, and `nil` when there is one that cannot be read: what a car
    /// is mapped to is then not known, which is not the same as nothing (#933).
    public func carsIfReadable() -> [Car]? {
        let url = directory.appending(path: Self.garageFileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return (try? Data(contentsOf: url)).flatMap { try? Self.decoder.decode([Car].self, from: $0) }
    }

    public func saveCars(_ cars: [Car]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encoder.encode(cars).write(to: directory.appending(path: Self.garageFileName), options: .atomic)
    }

    // MARK: - The files themselves

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func read(from url: URL) throws -> LogbookEntry {
        try decoder.decode(LogbookEntry.self, from: Data(contentsOf: url))
    }

    public static func write(_ entry: LogbookEntry, to url: URL) throws {
        try encoder.encode(entry).write(to: url, options: .atomic)
    }
}

extension LogbookEntry.LapRecord {
    private enum CodingKeys: String, CodingKey {
        case number, seconds, isComplete, cones, offCourse, sectors, topSpeed, minSpeed, notCounted
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let number = try c.decode(Int.self, forKey: .number)
        let seconds = try c.decodeIfPresent(Double.self, forKey: .seconds)
        let isComplete = try c.decode(Bool.self, forKey: .isComplete)
        // Absent before cones (#552): nothing was penalised.
        self.init(
            number: number, seconds: seconds, isComplete: isComplete,
            cones: try c.decodeIfPresent(Int.self, forKey: .cones) ?? 0,
            offCourse: try c.decodeIfPresent(Bool.self, forKey: .offCourse) ?? false,
            // Absent before #557: read again when the session is next shown.
            sectors: try c.decodeIfPresent([Double?].self, forKey: .sectors) ?? [],
            topSpeed: try c.decodeIfPresent(Double.self, forKey: .topSpeed),
            minSpeed: try c.decodeIfPresent(Double.self, forKey: .minSpeed),
            // Absent before #554: every lap counted.
            notCounted: try? c.decodeIfPresent(LapMark.Reason.self, forKey: .notCounted))
    }
}
