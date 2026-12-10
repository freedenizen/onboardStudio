import Foundation
import ProjectModel
import TelemetryKit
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
        #expect(session.mappedByUser.isEmpty, "the importer chose every column")
    }

    /// Coaching offers Map Attributes only for G the user sent somewhere: any level of the chain counts.
    @Test func theAttributesTheUserMappedAreKnown() throws {
        var settings = DataInputSettings()
        settings.attributeMappings[ChannelRole.lateralG.identifier] = AttributeMapping(source: "Altitude (m)")
        let byInput = try ProjectCompiler.importData(
            at: Self.csv, settings: settings,
            mappings: ProjectCompiler.attributeMappings(for: settings, in: Project(), global: AttributeMappingTable()))
        #expect(byInput.mappedByUser == [.lateralG])
        var global = AttributeMappingTable()
        global[ChannelRole.longitudinalG.identifier] = AttributeMapping(source: "Altitude (m)")
        let byGlobal = try ProjectCompiler.importData(
            at: Self.csv, settings: DataInputSettings(), mappings: AttributeMappingResolver(global: global))
        #expect(byGlobal.mappedByUser == [.longitudinalG])
    }
}
