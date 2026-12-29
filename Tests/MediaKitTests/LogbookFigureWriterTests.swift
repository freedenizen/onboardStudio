import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// The sessions `ids` read again as the app does it, for figures from a reading since corrected; returns
/// those whose file could not be read.
func readFiguresAgain(of ids: [UUID], in logbook: Logbook, tracks: TrackLibrary? = nil) async -> [UUID] {
    var unread: [UUID] = []
    for id in ids {
        let written = await LogbookFigureWriter(
            logbook: { logbook }, mappings: { logbook.mappings(allSessions: .init()) }, tracks: { tracks }
        ).write(id, keepingModified: false) { entry, mappings, tracks in
            LogbookReferences.readFiguresAgain(of: &entry, through: mappings, tracks: tracks)
        }
        if written.outcome == .missing { unread.append(id) }
    }
    return unread
}

/// What happens while a file is being read (#931): something is changed, and the reading that lands is
/// older than the Logbook.
extension LogbookMappingReadingTests {
    /// Runs its body the first time it is asked to, on whichever thread.
    final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var runs: Int { lock.withLock { count } }
        func callAsFunction(_ body: () -> Void) {
            if lock.withLock({
                count += 1
                return count == 1
            }) {
                body()
            }
        }
    }

    @MainActor func writer() -> LogbookFigureWriter {
        let logbook = logbook
        return LogbookFigureWriter(logbook: { logbook }, mappings: { logbook.mappings(allSessions: .init()) })
    }

    @MainActor @Test func anEditMadeWhileTheFileIsReadIsKeptWithTheFigures() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        let (logbook, once) = (logbook, Once())
        let written = await writer().write(entry.id, keepingModified: true) { figures, mappings, tracks in
            #expect(!Thread.isMainThread)
            once {
                var edited = entry
                edited.notes = "Cold tyres."
                try? logbook.save(edited)
            }
            return LogbookReferences.readFigures(of: &figures, through: mappings, tracks: tracks)
        }
        #expect(written.outcome == .read && once.runs == 1, "an edit of the notes is no reason to read it again")
        #expect(written.entry?.notes == "Cold tyres." && written.entry == logbook.entry(id: entry.id))
        #expect(try abs(ratio(written.entry?.topSpeed, entry.topSpeed) - 1 / Self.mph) < 1e-6)
    }

    /// Whoever writes in the background, the corners' reader as much as the mapping's own.
    @MainActor @Test(arguments: [true, false])
    func aMappingChangedWhileTheFileIsReadHasItReadAgain(cornersOnly: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        let (logbook, once) = (logbook, Once())
        let written = await writer().write(entry.id, keepingModified: true) { figures, mappings, tracks in
            once { try? logbook.changeMappings([.init(at: .car("Red"), rows: Self.kilometres.rows)]) }
            return cornersOnly
                ? LogbookReferences.readCorners(of: &figures, through: mappings, tracks: tracks)
                : LogbookReferences.readFigures(of: &figures, through: mappings, tracks: tracks)
        }
        #expect(written.outcome == .read && once.runs == 2)
        let kept = try #require(logbook.entry(id: entry.id))
        let corner = try #require(kept.corners.first?.minimumSpeed)
        #expect(try abs(corner / #require(entry.corners.first?.minimumSpeed) - 1 / 3.6 / Self.mph) < 1e-6)
        #expect(kept.figuresMappingKey == (cornersOnly ? nil : Self.kilometres.readingKey))
    }

    @MainActor @Test func figuresWrittenMeanwhileAreNotPutBackToOlderOnes() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var stale = try entered(car: "Red")
        let right = stale.optimalLap
        stale.optimalLap = (stale.optimalLap ?? 60) + 5
        try logbook.save(stale)
        let (logbook, id, once) = (logbook, stale.id, Once())
        // Read Laps Again on the same session, landing while its corners are read.
        let written = await writer().write(id, keepingModified: false) { figures, mappings, tracks in
            once {
                guard var entry = logbook.entry(id: id),
                    let session = LogbookReferences.load(entry, through: mappings, tracks: nil)
                else { return }
                entry.readLaps(of: session)
                try? logbook.save(entry)
            }
            return LogbookReferences.readCorners(of: &figures, through: mappings, tracks: tracks)
        }
        #expect(written.outcome == .read && once.runs == 2)
        #expect(logbook.entry(id: id)?.optimalLap == right)
    }

    @MainActor @Test func oneThatIsAlwaysOvertakenIsLeftAndOneRemovedIsNotBroughtBack() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered(car: "Red")
        let (logbook, once) = (logbook, Once())
        let left = await writer().write(entry.id, keepingModified: true) { figures, _, _ in
            once {}
            var other = entry
            other.topSpeed = Double(once.runs)
            try? logbook.save(other)
            figures.topSpeed = 0
            return .read
        }
        #expect(left.outcome == .missing && once.runs == 5 && left.entry?.topSpeed == 5)
        let gone = await writer().write(entry.id, keepingModified: true) { figures, _, _ in
            try? logbook.remove(id: entry.id)
            figures.topSpeed = 0
            return .read
        }
        #expect(gone.outcome == .nothingToDo && gone.entry == nil && logbook.entries().isEmpty)
    }

    // MARK: - The count, and what is asked for while it reads

    @MainActor @Test func theReaderCountsEachSessionAndTakesInWhatIsAskedMeanwhile() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let ids = try ["a.csv", "b.csv", "c.csv"].map { try entered($0, car: $0 == "c.csv" ? "Blue" : "Red").id }
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        let logbook = logbook
        var steps: [String] = []
        var rests = 0
        var reader: LogbookMappingReader?
        reader = LogbookMappingReader(
            writer: writer(), changed: { steps.append("\($0.done)/\($0.total)") },
            kept: { _ in
                // After the first: the other car is given one as well.
                guard logbook.cars().count == 1 else { return }
                try? logbook.changeMappings([.init(at: .car("Blue"), rows: Self.kilometres.rows)])
                reader?.read(logbook.entries(), through: logbook.mappings(allSessions: .init()))
            }, rested: { rests += 1 })
        reader?.read(logbook.entries(), through: logbook.mappings(allSessions: .init()))
        await reader?.finished()
        #expect(steps.first == "0/2" && steps.contains("1/3") && steps.contains("3/3") && steps.last == "0/0")
        #expect(rests == 1 && reader?.queue.isReading == false)
        #expect(logbook.mappings(allSessions: .init()).due(in: logbook.entries()).isEmpty)
        #expect(ids.compactMap { logbook.entry(id: $0)?.figuresMappingKey }.count == 3)
        // Nothing is due: nothing is said.
        steps = []
        reader?.read(logbook.entries(), through: logbook.mappings(allSessions: .init()))
        await reader?.finished()
        #expect(steps.isEmpty && rests == 1)
    }

    // MARK: - A session somebody is waiting for

    @MainActor @Test func whoeverWaitsForASessionGetsItAsTheLogbookReadsItThen() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered()
        var mapping = Self.metres
        var reads = 0
        let session = await LogbookReferences.readCurrent {
            (entry, SessionReading(mapping: mapping, processing: DataProcessing()))
        } read: { entry, asked in
            reads += 1
            let read = LogbookReferences.load(entry, as: asked, tracks: nil)
            // Changed while the file was being read.
            mapping = Self.kilometres
            return (read, nil)
        }
        #expect(reads == 2 && session?.mappingKey == Self.kilometres.readingKey)
    }

    // MARK: - The command line

    @Test func aFileIsReadThroughTheMappingOfTheSessionItIs() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try entered(car: "Red")
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        let url = try #require(entry.resolveFile())
        let reading = LogbookReferences.readingInForce(forFileAt: url, in: logbook)
        #expect(reading.mapping[Self.speed].sourceUnit == "m/s")
        var options = SessionBuilder.Options()
        options.read(as: reading)
        let read = try FormatDetector.importSession(at: url, options: options)
        let same = LogbookReferences.load(entry, as: reading, tracks: nil)
        #expect(read[.speed]?.maxValue == same?[.speed]?.maxValue)
        // Another logger's file kept with the session is not the session's own.
        let ecu = try copy("ecu.csv")
        let (hash, bytes) = try LogbookEntry.hash(of: ecu)
        entry.furtherFiles = [
            .init(path: ecu.path, contentHash: hash, byteCount: bytes, importerID: "racerender-csv")
        ]
        try logbook.save(entry)
        #expect(LogbookReferences.readingInForce(forFileAt: ecu, in: logbook) == .asInTheFile)
    }

    // MARK: - What a mapping does not move

    /// A clip's place on its session is the clocks', the driver's or the one worked out before; a
    /// mapping changes none of them, and a clip that has one is not lined up again.
    @Test func aClipStaysWhereItIsOnItsSession() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = try entered()
        let plain = try #require(LogbookReferences.load(entry, as: .asInTheFile, tracks: nil))
        // Another unit, turned round, and read from another column altogether.
        let tables = [
            Self.metres, AttributeMappingTable([Self.speed: AttributeMapping(reversed: true)]),
            AttributeMappingTable([Self.speed: AttributeMapping(source: "Throttle")]),
        ]
        var clip = ClipRecord(
            path: "/v/clip.mp4", byteCount: 1, fingerprint: "f", sessionID: entry.id, matchedBy: .byHand)
        #expect(clip.needsLineUp(inSession: entry.id, plain))
        clip.lineUp = .init(sessionID: entry.id, sessionTime: 12.5, origin: .soundAndMovement)
        for table in tables {
            let mapped = try #require(
                LogbookReferences.load(
                    entry, as: SessionReading(mapping: table, processing: DataProcessing()), tracks: nil))
            #expect(
                mapped.timeRange == plain.timeRange && mapped.epoch(forSessionTime: 1) == plain.epoch(forSessionTime: 1)
            )
            #expect(!clip.needsLineUp(inSession: entry.id, mapped))
            #expect(clip.start(inSession: entry.id, mapped) == 12.5)
        }
    }

    @MainActor @Test func filesAddedToTheLogbookAreReadOffTheMainThread() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = try copy()
        _ = await TrackDayImport.run([url], into: logbook, progress: { _, _, _ in #expect(!Thread.isMainThread) })
        #expect(logbook.entries().count == 1)
    }

    /// Leaving a lap out reads the laps again from the session as mapped. A file that counts its own laps
    /// has the same ones wherever its position is read from.
    @Test func aLapIsLeftOutOfASessionWhosePositionIsReadFromElsewhere() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var entry = try entered()
        let plain = try #require(LogbookReferences.load(entry, as: .asInTheFile, tracks: nil))
        let table = AttributeMappingTable([ChannelRole.latitude.identifier: AttributeMapping(source: "Lap")])
        let session = try #require(
            LogbookReferences.load(entry, as: SessionReading(mapping: table, processing: DataProcessing()), tracks: nil)
        )
        #expect(session[.latitude]?.values != plain[.latitude]?.values)
        let before = entry.laps
        let number = try #require(entry.bestLapNumber)
        let marked = entry.markLap(number, as: .traffic, in: session)
        #expect(marked && entry.laps.map(\.seconds) == before.map(\.seconds))
        #expect(entry.bestLapNumber != number && entry.figuresMappingKey == table.readingKey)
    }
}
