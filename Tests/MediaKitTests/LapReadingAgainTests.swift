import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #498 through the files: an entry as a build before #477 wrote it is read again, and comes to
/// what the same file gives when it is added now — with everything the driver wrote left alone.
@Suite("Reading an old entry's laps again (#498)", .serialized)
struct LapReadingAgainTests {
    static let csv = TrackDayImportTests.fixtures.appending(path: "racechrono-v2.csv")

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "lapreading-\(UUID().uuidString)"))
    }

    /// The fixture entered, then put back to what the old reading wrote.
    func oldEntry(in logbook: Logbook) async throws -> (old: LogbookEntry, fresh: LogbookEntry) {
        _ = await TrackDayImport.run([Self.csv], into: logbook)
        let fresh = try #require(logbook.entries().first)
        var old = fresh
        let session = try FormatDetector.importSession(
            at: Self.csv, options: SessionBuilder.Options(legacyFirstLap: true))
        old.readLaps(of: session)
        old.lapMeasurement = 1
        old.car = "Miata"
        old.notes = "Cold tyres."
        old.conditions = SessionConditions(weather: .rain, track: .wet)
        try logbook.save(old)
        return (old, fresh)
    }

    /// As the app does it: through the one writer, `meanwhile` running while the file is first read.
    func readLapsAgain(
        of ids: [UUID], in logbook: Logbook, meanwhile: @escaping @Sendable () -> Void = {}
    ) async -> [UUID] {
        let once = LogbookMappingReadingTests.Once()
        var unread: [UUID] = []
        for id in ids {
            let written = await LogbookFigureWriter(
                logbook: { logbook }, mappings: { logbook.mappings(allSessions: .init()) }
            ).write(id, keepingModified: false, withLaps: true) { entry, mappings, tracks in
                once(meanwhile)
                return LogbookReferences.readLapsAgain(of: &entry, through: mappings, tracks: tracks)
            }
            if written.outcome == .missing { unread.append(id) }
        }
        return unread
    }

    /// A mapping given to its car while the file is read: the laps come from a reading through it, and so
    /// do their speeds, and an edit made meanwhile stays.
    @Test func aMappingChangedMeanwhileIsTheOneTheLapsAreReadWith() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (old, fresh) = try await oldEntry(in: logbook)
        let table = AttributeMappingTable([ChannelRole.speed.identifier: AttributeMapping(sourceUnit: "km/h")])
        let unread = await readLapsAgain(of: [old.id], in: logbook) {
            var edited = old
            edited.notes = "Hot tyres."
            try? logbook.save(edited)
            _ = try? logbook.changeMappings([.init(at: .car("Miata"), rows: table.rows)])
        }
        #expect(unread.isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.laps.map(\.seconds) == fresh.laps.map(\.seconds) && read.bestLap == fresh.bestLap)
        #expect(read.figuresMappingKey == table.readingKey && read.notes == "Hot tyres.")
        let (mapped, plain) = try (#require(read.topSpeed), #require(fresh.topSpeed))
        #expect(abs(mapped / plain - 1 / 3.6) < 1e-6)
    }

    @Test func anOldEntryComesToWhatTheFileGivesNow() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (old, fresh) = try await oldEntry(in: logbook)
        // As the old build left it: the first lap partial, one complete lap fewer.
        #expect(old.needsLapReading)
        #expect(old.laps.first?.isComplete == false)
        #expect(old.completeLapCount == fresh.completeLapCount - 1)

        #expect(await readLapsAgain(of: [old.id], in: logbook).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.laps == fresh.laps && read.bestLap == fresh.bestLap && read.bestLapNumber == fresh.bestLapNumber)
        #expect(read.optimalLap == fresh.optimalLap && read.fastestRollingLap == fresh.fastestRollingLap)
        #expect(read.lapMeasurement == LogbookEntry.lapMeasurement && !read.needsLapReading)
        // What the driver wrote is still there.
        #expect(read.car == "Miata" && read.notes == "Cold tyres." && read.conditions.weather == .rain)
        #expect(read.id == old.id && read.trackDayID == old.trackDayID)
        // Asked again, there is nothing left to do.
        #expect(await readLapsAgain(of: [old.id], in: logbook).isEmpty)
        #expect(logbook.entry(id: old.id) == read)
    }

    @Test func anEntryWhoseFileIsGoneIsLeftAsItWas() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var (old, _) = try await oldEntry(in: logbook)
        old.file.path = "/nowhere/session.csv"
        old.file.bookmark = nil
        try logbook.save(old)
        #expect(await readLapsAgain(of: [old.id], in: logbook) == [old.id])
        let kept = try #require(logbook.entry(id: old.id))
        #expect(kept.laps == old.laps && kept.lapMeasurement == 1, "still offered when the file is back")
    }
}
