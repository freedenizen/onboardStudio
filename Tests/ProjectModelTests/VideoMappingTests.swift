import Foundation
import Testing

@testable import ProjectModel

/// The Logbook's attribute mapping as a video keeps it (#933), and projects saved before it could.
@Suite("A video's copy of the Logbook's attribute mapping (#933)")
struct VideoMappingTests {
    static let session = UUID()
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/schema-19.onboardproj/project.json")
    static let copy = AttributeMappingTable([
        "speed": AttributeMapping(source: "gps_speed", sourceUnit: "m/s", displayUnit: "mph"),
        "absActive": AttributeMapping(source: "analog_1", threshold: 1500),
        "lateralG": AttributeMapping(reversed: true),
    ])

    static func data(
        _ mapping: AttributeMappingTable?, own: AttributeMappingTable = AttributeMappingTable()
    ) -> Input {
        var settings = DataInputSettings(attributeMappings: own)
        settings.logbookEntryID = session
        settings.logbookMapping = mapping
        return Input(label: "data", source: MediaReference(path: "log.csv"), kind: .data(settings))
    }

    static func root(_ project: Project) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
    }

    // MARK: - The file

    @Test func theCopyIsKept() throws {
        let opened = try Project.decode(try Project(inputs: [Self.data(Self.copy)]).encoded())
        #expect(opened.inputs[0].dataSettings?.logbookMapping == Self.copy)
        #expect(opened.inputs[0].dataSettings?.attributeMappings.isEmpty == true)
    }

    /// Nothing mapped in the Logbook is not the same as not following it: Settings is still kept out.
    @Test func anEmptyCopyIsNotNoCopy() throws {
        let opened = try Project.decode(try Project(inputs: [Self.data(AttributeMappingTable())]).encoded())
        #expect(opened.inputs[0].dataSettings?.logbookMapping == AttributeMappingTable())
    }

    @Test func anInputWithoutOneWritesNothing() throws {
        let text = try #require(String(data: try Project(inputs: [Self.data(nil)]).encoded(), encoding: .utf8))
        #expect(!text.contains("logbookMapping"))
        #expect(try Project.decode(Data(text.utf8)).inputs[0].dataSettings?.logbookMapping == nil)
    }

    /// Read as none, it would hand the file to this Mac's own mapping and draw something else.
    @Test func aDamagedCopyIsAnError() throws {
        let text = try #require(String(data: try Project(inputs: [Self.data(Self.copy)]).encoded(), encoding: .utf8))
        let damaged = text.replacing("\"m\\/s\"", with: "7")
        try #require(damaged != text)
        #expect(throws: DecodingError.self) { try Project.decode(Data(damaged.utf8)) }
    }

    // MARK: - Saved before

    /// Written by the build before (`Tests/Fixtures/README.md`): mapped by the file and by the video, and
    /// entered in a Logbook, which says nothing about following it.
    @Test func aProjectSavedAtSchema19KeepsItsOwnChain() throws {
        let saved = try Data(contentsOf: Self.fixture)
        let raw = try JSONDecoder().decode(Project.self, from: saved)
        #expect(raw.schemaVersion == 19)
        let opened = try Project.decode(saved)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 20)
        let settings = opened.dataInputs.compactMap(\.dataSettings)
        #expect(settings.count == 2)
        #expect(settings.allSatisfy { $0.logbookEntryID != nil && $0.logbookMapping == nil })
        #expect(settings.allSatisfy { !$0.attributeMappings.isEmpty } && !opened.settings.attributeMappings.isEmpty)
        // Nothing but the version is changed by opening it, and a data file is pinned to the reading its
        // build had of a RaceChrono session that was resumed (#1002, #1004), to its own traffic marks (#937), and to be asked about its processing (#935).
        var expected = raw
        expected.schemaVersion = Project.currentSchemaVersion
        for index in expected.inputs.indices {
            expected.inputs[index].changeDataSettings {
                ($0.legacyFirstRecordingOnly, $0.isProcessingUnanswered) = (true, true)
                ($0.legacyLapsAcrossStops, $0.legacyOwnTraffic) = (true, true)
            }
        }
        #expect(opened == expected)
    }

    /// Whatever the file says: no build before could follow the Logbook's mapping.
    @Test func aProjectThatSays19FollowsNothing() throws {
        let own = AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "km/h")])
        var root = try Self.root(Project(inputs: [Self.data(Self.copy, own: own)]))
        root["schemaVersion"] = 19
        let settings = try Project.decode(try JSONSerialization.data(withJSONObject: root)).inputs[0].dataSettings
        #expect(settings?.logbookMapping == nil)
        #expect(settings?.attributeMappings == own && settings?.logbookEntryID == Self.session)
    }

    // MARK: - What is in force

    static let settingsTable = AttributeMappingTable([
        "speed": AttributeMapping(source: "s", sourceUnit: "km/h", displayUnit: "km/h"),
        "rpm": AttributeMapping(source: "s_rpm"),
    ])
    static let videoTable = AttributeMappingTable([
        "speed": AttributeMapping(sourceUnit: "ft/s"), "brake": AttributeMapping(source: "v_brake", reversed: true),
    ])
    static let fileTable = AttributeMappingTable([
        "speed": AttributeMapping(source: "f"), "brake": AttributeMapping(source: "f_brake"),
    ])

    static func project(_ mapping: AttributeMappingTable?) -> Project {
        var project = Project(inputs: [data(mapping, own: fileTable)])
        project.settings.attributeMappings = videoTable
        return project
    }

    static func inForce(_ mapping: AttributeMappingTable?) throws -> AttributeMappingResolver {
        let project = project(mapping)
        return project.mappingResolver(
            for: try #require(project.inputs[0].dataSettings), allSessions: settingsTable)
    }

    @Test func aFileThatFollowsIsReadWithItsCopyAlone() throws {
        #expect(try Self.inForce(Self.copy).folded == Self.copy)
        #expect(try Self.inForce(Self.copy).resolved("brake").isAutomatic, "the video's own is not asked")
        #expect(try Self.inForce(Self.copy).resolved("rpm").isAutomatic, "and neither is Settings")
        #expect(try Self.inForce(AttributeMappingTable()).folded.isEmpty)
    }

    @Test func anyOtherHasTheChainItAlwaysHad() throws {
        let chain = try Self.inForce(nil)
        #expect(
            chain
                == AttributeMappingResolver(global: Self.settingsTable, project: Self.videoTable, input: Self.fileTable)
        )
        #expect(
            chain.folded["speed"] == AttributeMapping(source: "f", sourceUnit: "ft/s", displayUnit: "km/h"))
        // A reversal belongs to the column it was given for (#817).
        #expect(chain.folded["brake"] == AttributeMapping(source: "f_brake"))
        for role in chain.mappedRoles { #expect(chain.folded[role] == chain.resolved(role), "\(role)") }
        #expect(Set(chain.folded.rows.keys) == chain.mappedRoles)
    }
}
