import Foundation
import Testing

@testable import TelemetryKit

/// #932: what a file offers the Attributes window, measured once and off the main thread.
@Suite("Attribute columns (#932)")
struct AttributeColumnsTests {
    @Test func aMeasuredSessionOffersWhatItsPartsSay() {
        let session = LikelyChannelTests.Drive().session()
        let columns = AttributeColumns(measuring: session)
        #expect(columns.columns == SourceColumnList.unique(session.sourceColumns))
        #expect(columns.details == SourceColumnList.details(in: session))
        #expect(columns.likely == UnnamedChannels.likelyColumns(in: session))
        #expect(columns.likely.columns[.rpm] == ["canbus_10024"])
        #expect(columns.sources["speed"] == "speed")
        #expect(columns.units["speed"] == session.recordedUnit(of: .speed))
        #expect(columns.supplied == Set(session.channels.keys))
    }

    /// Nothing is ranked for a file that names all its channels.
    @Test func aFileThatNamesItsChannelsHasNoLikelyColumns() {
        let drive = LikelyChannelTests.Drive()
        let columns = AttributeColumns(
            measuring: TelemetrySession(
                info: SessionInfo(sourceFormat: "synthetic"),
                channels: [
                    Channel(role: .rpm, name: "Engine", unit: .none, times: drive.times, values: drive.rpm)
                ]))
        #expect(columns.likely == UnnamedChannels.LikelyColumns())
        #expect(columns.sources["rpm"] == "Engine")
        #expect(columns.sources["speed"] == nil)
    }

    /// A column mapped by hand is read in its own unit, though the file was measured with no mapping, and not
    /// in the unit of the column the attribute is supplied from.
    @Test func aColumnMappedByHandHasTheUnitTheFileGivesIt() {
        let drive = LikelyChannelTests.Drive()
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [Channel(role: .rpm, name: "Engine", unit: .rpm, times: drive.times, values: drive.rpm)])
        session.importReport.columns = [
            .init(id: 0, name: "Engine", unit: .rpm), .init(id: 1, name: "Line", unit: .kilopascal),
            .init(id: 2, name: "line", unit: .bar), .init(id: 3, name: "count"),
        ]
        let columns = AttributeColumns(measuring: session)
        #expect(columns.unit(of: .brakePressureFront, from: "LINE") == .kilopascal, "the first is read")
        #expect(columns.unit(of: .brakePressureFront, from: nil) == nil)
        #expect(columns.unit(of: .rpm, from: nil) == .rpm && columns.unit(of: .rpm, from: "engine") == .rpm)
        #expect(columns.unit(of: .rpm, from: "Line") == .kilopascal)
        #expect(columns.unit(of: .rpm, from: "count") == TelemetryUnit.none, "a column with no unit")
        #expect(columns.unit(of: .rpm, from: "not in the file") == .rpm)
    }

    @Test func nothingReadOffersNothing() {
        let columns = AttributeColumns()
        #expect(columns.columns.isEmpty && columns.supplied.isEmpty && columns.sources.isEmpty)
    }
}
