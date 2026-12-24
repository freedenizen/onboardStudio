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

    @Test func nothingReadOffersNothing() {
        let columns = AttributeColumns()
        #expect(columns.columns.isEmpty && columns.supplied.isEmpty && columns.sources.isEmpty)
    }
}
