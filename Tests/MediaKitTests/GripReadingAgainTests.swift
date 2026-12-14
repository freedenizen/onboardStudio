import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #828 through the files: an entry whose grip was learned before each lap's recorded G was checked
/// against the GPS is read again from its file, by itself, and comes to what the file gives when it
/// is added now. One read then that showed no grip is left; one whose file is gone keeps its grip.
@Suite("Reading an old entry's grip again (#828)", .serialized)
struct GripReadingAgainTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "grip-\(UUID().uuidString)")

    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }

    static let file = TrackDayImportTests.fixtures.appending(path: "coaching-laps.csv")

    /// The fixture entered now, and the same entry as a build before #828 kept it: a limit it would
    /// not learn now, at the first measurement.
    func entries() throws -> (old: LogbookEntry, fresh: LogbookEntry) {
        let session = try FormatDetector.importSession(at: Self.file)
        let fresh = try LogbookEntry.make(
            session: session, file: Self.file, importerID: RaceRenderCSVImporter.id, circuitID: nil)
        var old = fresh
        old.grip = GripRecord(envelope: GripEnvelope(circle: 3), bestLap: nil)
        old.gripMeasurement = 1
        old.notes = "New pads."
        try logbook.save(old)
        return (old, fresh)
    }

    @Test func anEntryMeasuredBeforeIsMeasuredAgain() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (old, fresh) = try entries()
        #expect(fresh.grip != nil && !fresh.needsGripReading && !fresh.needsReadingAgain)
        #expect(old.needsGripReading && old.needsReadingAgain && !old.needsFigureReading)

        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.grip == fresh.grip, "learned as the file gives it now")
        #expect(read.gripMeasurement == LogbookEntry.gripMeasurement && !read.needsReadingAgain)
        #expect(read.notes == "New pads." && read.laps == fresh.laps, "everything else as it was")
    }

    /// #830: an entry learned before left and right were settled — a left-positive logger's
    /// envelope mirrored — is read again once, by itself, and keeps the rest.
    @Test func anEntryMeasuredBeforeLeftAndRightWereSettledIsMeasuredAgain() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, fresh) = try entries()
        let envelope = try #require(fresh.grip?.envelope)
        old.grip = GripRecord(envelope: envelope.mirrored, bestLap: fresh.grip?.bestLap)
        old.gripMeasurement = 2
        try logbook.save(old)
        #expect(old.needsGripReading && old.needsReadingAgain)

        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.grip == fresh.grip && read.gripMeasurement == LogbookEntry.gripMeasurement)
        #expect(!read.needsReadingAgain && read.notes == "New pads.")
    }

    /// #859: an entry learned before samples no car makes were left out — a reach one short run of
    /// them set — is read again once, by itself, and keeps the rest.
    @Test func anEntryMeasuredBeforeImpossibleSamplesWereLeftOutIsMeasuredAgain() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, fresh) = try entries()
        old.grip = GripRecord(envelope: GripEnvelope(circle: 3), bestLap: fresh.grip?.bestLap)
        old.gripMeasurement = 3
        try logbook.save(old)
        #expect(old.needsGripReading && old.needsReadingAgain && old.currentGrip == nil)

        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook).isEmpty)
        let read = try #require(logbook.entry(id: old.id))
        #expect(read.grip == fresh.grip && read.gripMeasurement == LogbookEntry.gripMeasurement)
        #expect(!read.needsReadingAgain && read.notes == "New pads.")
    }

    @Test func anEntryThatShowedNoGripIsLeft() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, _) = try entries()
        old.grip = nil
        try logbook.save(old)
        #expect(!old.needsGripReading)
        var never = old
        never.gripMeasurement = 0
        #expect(never.needsGripReading, "never measured at all: still read when shown")
    }

    @Test func anEntryWhoseFileIsGoneKeepsItsGrip() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        var (old, _) = try entries()
        old.file.path = "/nowhere/session.csv"
        old.file.bookmark = nil
        try logbook.save(old)
        #expect(LogbookReferences.readFiguresAgain(of: [old.id], in: logbook) == [old.id])
        let kept = try #require(logbook.entry(id: old.id))
        #expect(kept.grip == old.grip && kept.needsGripReading, "read when the file is back")
    }
}
