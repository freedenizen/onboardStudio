import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// #818 through the door a project uses: a data input saved before reads its coaching as it did.
@Suite("Coaching gap and mapped G of a data input (#818)")
struct MappedGImportTests {
    static let csv = TrackDayImportTests.fixtures.appending(path: "racechrono-v2.csv")

    @Test func aSavedProjectsInputKeepsItsCoaching() throws {
        var settings = DataInputSettings()
        settings.legacyGapAtReferenceEnd = true
        settings.legacyMappedGUnchecked = true
        let session = try ProjectCompiler.importData(at: Self.csv, settings: settings)
        #expect(session.legacyGapAtReferenceEnd && session.legacyMappedGUnchecked)
    }

    @Test func aNewInputReadsTheNewWay() throws {
        let session = try ProjectCompiler.importData(at: Self.csv, settings: DataInputSettings())
        #expect(!session.legacyGapAtReferenceEnd && !session.legacyMappedGUnchecked)
    }
}
