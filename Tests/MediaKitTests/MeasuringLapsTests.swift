import Foundation
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: which sessions' laps a satellite picture must reach, where no government source covers the circuit.
@MainActor @Suite("The laps a satellite picture is asked for (#942)")
struct MeasuringLapsTests {
    typealias Plan = AerialPhotoPlan

    /// Kirkistown, where nobody has open photos; a kilometre of it to the west, one to the east, and Thunderhill.
    static let circuit = CircuitCatalog.circuit(id: "Q6415707")
    static let west = GeoBox.degrees(-5.485, 54.45, -5.469, 54.459)
    static let east = GeoBox.degrees(-5.472, 54.452, -5.455, 54.461)
    static let elsewhere = GeoBox.degrees(-122.336, 39.537, -122.325, 39.542)

    /// A session, newer the later its day, and the space its laps took: `nil` for a file that is not there.
    typealias Driven = (entry: LogbookEntry, laps: GeoBox?)

    static func session(_ day: Double, _ laps: GeoBox?, _ configuration: String? = nil) throws -> Driven {
        let circuit = try #require(circuit)
        return (AerialPhotoPlanTests.session(at: circuit.id, day: day, configuration: configuration), laps)
    }

    /// The box asked for with the first of `sessions` open in the sheet, and how many files were read for it.
    static func box(_ sessions: [Driven]) async throws -> (box: GeoBox?, read: Int) {
        let circuit = try #require(circuit)
        try #require(AerialPhotoSource.covering(circuit).isEmpty, "no government source covers it")
        let shown = try #require(sessions.first).entry
        var read = 0
        let laps = await Plan.laps(
            of: Plan.sessionsToMeasure(at: circuit, in: sessions.map(\.entry), showing: shown), at: circuit,
            from: AerialPhotoSource.measuring
        ) { entry in
            read += 1
            return sessions.first { $0.entry.id == entry.id }?.laps.map(Result.success) ?? .failure(.unread)
        }
        let box = (try? laps.get()).flatMap {
            AerialPhotoLookup.box(for: $0, at: circuit, from: AerialPhotoSource.measuring)
        }
        return (box, read)
    }

    @Test func twoConfigurationsGiveOneBoxThatHoldsBoth() async throws {
        let sessions = [try Self.session(1, Self.west, "National"), try Self.session(2, Self.east, "Club")]
        for sessions in [sessions, sessions.reversed()] {
            let box = try #require(try await Self.box(sessions).box)
            #expect(box.contains(Self.west) && box.contains(Self.east))
        }
        let one = try #require(try await Self.box([sessions[0]]).box)
        #expect(one.contains(Self.west) && !one.contains(Self.east))
    }

    /// Whichever comes last, and whether it is of a configuration of its own or stands before a good one of the same.
    @Test func aMisfiledSessionHasNoSay() async throws {
        let good = [try Self.session(1, Self.west, "National"), try Self.session(2, Self.east, "Club")]
        let whole = try #require(try await Self.box(good).box)
        for (day, configuration) in [(0.0, "A"), (3, "Z"), (3, "National"), (3, "Club"), (0, "Club")] {
            let misfiled = try Self.session(day, Self.elsewhere, configuration)
            for sessions in [good + [misfiled], [misfiled] + good] {
                #expect(try await Self.box(sessions).box == whole, "\(day) \(configuration)")
            }
        }
        // Nor one whose file is gone.
        #expect(try await Self.box(good + [Self.session(3, nil, "Club")]).box == whole)
        // Only when none was driven here is that said.
        #expect(try await Self.box([Self.session(1, Self.elsewhere)]).box == nil)
    }

    /// The picture reaches the lap the edges are measured along, though a newer session of its configuration does not.
    @Test func theSessionInTheSheetIsAlwaysReached() async throws {
        let sessions = [try Self.session(1, Self.west), try Self.session(2, Self.east), try Self.session(3, Self.east)]
        let (box, read) = try await Self.box(sessions)
        #expect(box?.contains(Self.west) == true)
        #expect(read == 1, "one file of a configuration is enough")
    }

    /// An open photo's laps are read as they were: those of the sources that cover the circuit.
    @Test func anOpenPhotosLapsAreJoinedAsBefore() async throws {
        let circuit = try #require(CircuitCatalog.circuit(id: "Q7799154"))
        let entries = [("A", 1.0), ("B", 2), ("C", 3)].map {
            AerialPhotoPlanTests.session(at: circuit.id, day: $0.1, configuration: $0.0)
        }
        let here = GeoBox.degrees(-122.336, 39.537, -122.33, 39.542)
        let laps = [here, Self.elsewhere, Self.west]
        let due = try #require(Plan.due(at: circuit, in: entries))
        let together = await Plan.laps(
            of: due.sessions, at: circuit, from: AerialPhotoSource.covering(circuit)
        ) { entry in entries.firstIndex { $0.id == entry.id }.map { .success(laps[$0]) } ?? .failure(.unread) }
        #expect(together == .success(here.union(Self.elsewhere)))
    }
}

/// #942: what a government's service of tiles says when it says nothing is not that there is no photo, and so does not
/// let the companies be asked in its place.
@Suite("A government source that gives no tile (#942)")
struct MissingTilesTests {
    @Test func onlyMapTilersNoContentIsNoTile() {
        func missing(_ source: AerialPhotoSource) -> Set<Int>? {
            guard case .tiles(let tiles) = source.service else { return nil }
            return tiles.missing
        }
        let governments = AerialPhotoSource.all.compactMap(missing)
        #expect(governments.count == 5 && governments.allSatisfy { $0 == [404] })
        #expect(missing(.mapbox) == [404] && missing(.mapTiler) == [404, 204])
    }

    @Test(arguments: [204, 404])
    func aGovernmentSourceThatSaysNothingStillStandsBeforeTheCompanies(status: Int) async throws {
        try await AerialPhotoStoreTests.withStore { store in
            let now = AerialPhotoPlanMeasuringTests.now
            let circuit = Circuit(id: "Q1", name: "Test", latitude: 34.845, longitude: 136.54, country: "JP")
            try #require(AerialPhotoSource.covering(circuit) == [.japan])
            let service = AerialPhotoTilesFetchTests.Service { _, _ in (Data(), status) }
            let box = GeoBox.degrees(136.538, 34.843, 136.542, 34.847)
            func fetch() async throws {
                try await service.fetcher(store).fetch(box, for: circuit.id, from: [.japan], now: now)
            }
            if status == 404 {
                try await fetch()
            } else {
                await #expect(throws: AerialPhotoFetcher.Failure.answer(204)) { try await fetch() }
                let asked = service.asked.withLock { $0 }
                #expect(asked.contains { url in asked.count { $0 == url } == 2 }, "once more, as any that is lost")
            }
            let record = store.record(for: circuit.id)
            #expect((record != nil) == (status == 404), "no photo is written down only when it was said")
            #expect(
                AerialPhotoPlan.mayMeasureOnSatellite(at: circuit, record: record, now: now) == (status == 404))
        }
    }
}
