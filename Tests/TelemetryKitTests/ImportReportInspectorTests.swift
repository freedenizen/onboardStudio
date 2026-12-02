import Testing

@testable import TelemetryKit

/// The data inspector counts the file's columns once (#759): it said "N columns, N read, N worth
/// a look" under a Channels figure that was a fourth number.
@Suite("The inspector's count of a file's columns (#759)")
struct ImportReportInspectorTests {
    func report(clean: Int, attention: Int = 0, skipped: Int = 0) -> ImportReport {
        var columns: [ImportReport.Column] = []
        for index in 0..<clean {
            columns.append(.init(id: index, name: "c\(index)", unit: .percent, role: .aux("c\(index)")))
        }
        for index in 0..<attention {
            columns.append(.init(id: 100 + index, name: "n\(index)", role: .aux("n\(index)"), notes: [.noUnit]))
        }
        for index in 0..<skipped {
            columns.append(.init(id: 200 + index, name: "s\(index)", notes: [.empty]))
        }
        return ImportReport(columns: columns)
    }

    @Test func aCleanFileSaysSoWithItsCount() {
        #expect(report(clean: 12).inspectorSummary == "All 12 columns read cleanly.")
        #expect(report(clean: 1).inspectorSummary == "The file's one column read cleanly.")
    }

    @Test func someToLookAtAreCountedOnce() {
        #expect(report(clean: 10, attention: 3).inspectorSummary == "Of 13 columns, 3 need a look.")
        #expect(report(clean: 10, attention: 1).inspectorSummary == "Of 11 columns, 1 needs a look.")
        // A column that was not read is one to look at, and counted with the rest.
        #expect(report(clean: 10, skipped: 2).inspectorSummary == "Of 12 columns, 2 need a look.")
        #expect(!report(clean: 10, attention: 3).inspectorSummary.contains("read,"))
    }

    /// The Channels figure says what it counts when it is not the columns read.
    @Test func derivedChannelsAreSaid() {
        let file = report(clean: 10, attention: 2, skipped: 1)
        #expect(file.channelsFigure(channels: 12) == "12")
        #expect(file.channelsFigure(channels: 15) == "15, 3 worked out from the others")
        #expect(ImportReport().channelsFigure(channels: 4) == "4")
    }
}
