import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #817 through the door a project uses: an attribute mapped to the archive's accelerometer axis
/// and marked reversed is read with its sign turned, and the axis under its own name is not.
@Suite("A reversed axis through the import (#817)")
struct ReversedAxisImportTests {
    static let archive = TrackDayImportTests.fixtures.appending(path: "session.rcz")

    func session(reversed: Bool?) throws -> TelemetrySession {  // swiftlint:disable:this discouraged_optional_boolean
        var settings = DataInputSettings()
        settings.attributeMappings["lateralG"] = AttributeMapping(source: "x_acc", reversed: reversed)
        return try ProjectCompiler.importData(
            at: Self.archive, settings: settings,
            mappings: AttributeMappingResolver(input: settings.attributeMappings))
    }

    @Test func theAttributeIsReadReversed() throws {
        let asItIs = try #require(try session(reversed: nil)[.lateralG])
        let reversed = try #require(try session(reversed: true)[.lateralG])
        #expect(!asItIs.values.isEmpty)
        #expect(reversed.values == asItIs.values.map { $0 == 0 ? 0 : -$0 })
        #expect(try #require(try session(reversed: true)[.aux("x_acc")]).values == asItIs.values)
        #expect(try #require(try session(reversed: false)[.lateralG]).values == asItIs.values)
    }
}
