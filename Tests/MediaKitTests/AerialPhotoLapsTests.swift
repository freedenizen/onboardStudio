import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #965: one session that cannot say where it was driven, a camera's recording whose GPS never had a fix, stood for
/// every other at the circuit.
@MainActor @Suite("Which sessions say where a photo is asked for (#965)")
struct AerialPhotoLapsTests {
    typealias Plan = AerialPhotoPlan
    static let track = GeoBox.degrees(-122.336, 39.537, -122.325, 39.542)
    static let paddock = GeoBox.degrees(-122.332, 39.538, -122.331, 39.539)
    static let circuit = CircuitCatalog.circuit(id: "Q7799154")

    /// What there is to find in a session's file.
    enum File { case track, paddock, noPosition, gone }

    /// `known` is whether the Logbook has looked at the file's GPS, as it does when a session is added.
    static func session(
        _ day: Double, laps: Int = 0, _ configuration: String? = nil, known: Bool = false, positions: Bool = true
    ) throws -> LogbookEntry {
        let circuit = try #require(circuit)
        var entry = AerialPhotoPlanTests.session(at: circuit.id, day: day, configuration: configuration)
        entry.laps = (0..<laps).map { LogbookEntry.LapRecord(number: $0 + 1, seconds: 100, isComplete: true) }
        if known { entry.readGPS(of: session(positions: positions)) }
        return entry
    }

    /// A session with an accelerometer, going round in a ring when it has positions, and its GPS judged.
    static func session(positions: Bool) -> TelemetrySession {
        var session = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [])
        let times = (0..<100).map(Double.init)
        func add(_ role: ChannelRole, _ values: [Double]) {
            session.add(Channel(role: role, name: "\(role)", unit: .none, times: times, values: values))
        }
        add(.longitudinalG, times.map { sin($0) })
        guard positions else { return session }
        add(.latitude, times.map { 39.5395 + 0.002 * sin($0 / 10) })
        add(.longitude, times.map { -122.33 + 0.004 * cos($0 / 10) })
        session.gpsQuality = GPSQuality.measure(session)
        return session
    }

    /// The space found, and the sessions whose files were read for it, in order.
    static func read(
        _ due: Plan.Due?, _ files: [(entry: LogbookEntry, file: File)]
    ) async throws -> (laps: Result<GeoBox, Plan.NoLaps>, read: [UUID]) {
        let due = try #require(due)
        var read: [UUID] = []
        let laps = await Plan.laps(
            of: due.sessions, at: due.circuit, from: AerialPhotoSource.covering(due.circuit)
        ) { entry in
            read.append(entry.id)
            switch files.first(where: { $0.entry.id == entry.id })?.file {
            case .track: return .success(track)
            case .paddock: return .success(paddock)
            case .noPosition: return .failure(.noPosition)
            case .gone, nil: return .failure(.unread)
            }
        }
        return (laps, read)
    }

    /// By hand, and by itself with every session new.
    static func both(_ entries: [LogbookEntry]) throws -> [Plan.Due?] {
        let circuit = try #require(circuit)
        return [
            Plan.due(at: circuit, in: entries),
            Plan.due(in: entries, since: AerialPhotoPlanTests.began, records: [:]).first,
        ]
    }

    @Test(arguments: [true, false])
    func aLaterSessionWithNoPositionDoesNotStandForTheOthers(known: Bool) async throws {
        let driven = try (1...4).map { try Self.session(Double($0), laps: 5) }
        let camera = try Self.session(5, known: known, positions: false)
        let files = driven.map { ($0, File.track) } + [(camera, .noPosition)]
        for due in try Self.both(files.map(\.0)) {
            let (laps, read) = try await Self.read(due, files)
            #expect(laps == .success(Self.track))
            #expect(read == [driven[3].id], "the newest with laps, and no other file")
        }
    }

    /// Whichever cannot say where it was driven, and why, the next one of its configuration is asked.
    @Test func theNextSessionIsReadWhenOneCannotSay() async throws {
        let entries = try (1...4).map { try Self.session(Double($0), laps: 5) }
        let files = Array(zip(entries, [File.track, .track, .noPosition, .gone]))
        for due in try Self.both(entries) {
            let (laps, read) = try await Self.read(due, files)
            #expect(laps == .success(Self.track))
            #expect(read == [entries[3].id, entries[2].id, entries[1].id])
        }
    }

    /// A newer session with positions and no lap may never have left the paddock.
    @Test func aSessionWithLapsIsReadBeforeANewerOneWithout() async throws {
        let entries = [try Self.session(1, laps: 5), try Self.session(2)]
        for due in try Self.both(entries) {
            let (laps, read) = try await Self.read(due, [(entries[0], .track), (entries[1], .paddock)])
            #expect(laps == .success(Self.track))
            #expect(read == [entries[0].id])
            #expect(due?.through == entries[1].added, "the photo is held against every session there")
        }
        // Without laps anywhere, what there is is used.
        let alone = try await Self.read(try Self.both([entries[1]])[0], [(entries[1], .paddock)])
        #expect(alone.laps == .success(Self.paddock))
    }

    /// Each configuration still has its say, and one of nothing but such recordings has none.
    @Test func everyConfigurationIsHeardOnce() async throws {
        let entries = [
            try Self.session(1, laps: 5, "East"), try Self.session(2, laps: 5, "West"),
            try Self.session(3, "West"), try Self.session(4, "Club"),
        ]
        let files = Array(zip(entries, [File.track, .paddock, .noPosition, .noPosition]))
        for due in try Self.both(entries) {
            let (laps, read) = try await Self.read(due, files)
            #expect(laps == .success(Self.track.union(Self.paddock)))
            #expect(Set(read) == [entries[0].id, entries[1].id, entries[3].id])
        }
    }

    /// Otherwise it would be due again at every launch, as it can never be held against a photo.
    @Test func aSessionKnownToHaveNoPositionMakesNoCircuitDue() throws {
        let circuit = try #require(Self.circuit)
        let camera = try Self.session(3, known: true, positions: false)
        let logger = try Self.session(4, laps: 5, known: true)
        try #require(camera.isWithoutPositions && !logger.isWithoutPositions)
        #expect(try !Self.session(3).isWithoutPositions, "nobody has looked")
        let photo = try AerialPhotoPlanTests.record(circuit, photo: true, through: 2)
        for records in [[:], [circuit.id: photo]] {
            func due(_ entries: [LogbookEntry]) -> [Plan.Due] {
                Plan.due(in: entries, since: AerialPhotoPlanTests.began, records: records)
            }
            #expect(due([camera]).isEmpty)
            // Laps driven later are still held against the photo.
            #expect(due([camera, logger]).map(\.through) == [logger.added])
        }
        // The button is there all the same, to say why there is no photo.
        #expect(Plan.due(at: circuit, in: [camera]) != nil)
    }

    @Test func whyThereIsNoPhotoIsTrue() async throws {
        let entries = [
            try Self.session(1), try Self.session(2), try Self.session(3, known: true, positions: false),
        ]
        func why(_ first: File, _ second: File, _ count: Int = 3) async throws -> Plan.NoLaps? {
            let files = [(entries[0], first), (entries[1], second), (entries[2], File.noPosition)]
            let due = try Self.both(Array(entries.prefix(count)))[0]
            guard case .failure(let why) = try await Self.read(due, files).laps else { return nil }
            return why
        }
        #expect(try await why(.noPosition, .noPosition) == .noPosition)
        #expect(try await why(.gone, .gone, 2) == .unread)
        #expect(try await why(.gone, .gone) == .noPositionOrUnread)
        #expect(try await why(.gone, .noPosition, 2) == .noPositionOrUnread)
        #expect(try await why(.noPosition, .gone, 2) == .noPositionOrUnread)

        #expect(Plan.NoLaps.unread.words.hasPrefix("No session here could be read, so"))
        #expect(Plan.NoLaps.noPosition.words.hasPrefix("No session here has a GPS position, so"))
        #expect(!Plan.NoLaps.noPosition.words.contains("file"), "every file is where it was")
        #expect(Plan.NoLaps.noPositionOrUnread.words.contains("the other sessions' files"))
    }

    /// What a session read from its file says, and one that could not be.
    @Test func aFileThatIsGoneIsNotOneWithNoPosition() {
        #expect(Plan.driven(in: nil) == .failure(.unread))
        #expect(Plan.driven(in: Self.session(positions: false)) == .failure(.noPosition))
        let driven = try? Plan.driven(in: Self.session(positions: true)).get()
        #expect(driven.map { $0.widthMeters > 500 && $0.heightMeters > 300 } == true)
    }
}
