import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// Channels a file has no names for, and what is said of them (#657).
@Suite("Unnamed channels (#657)")
struct UnnamedChannelsTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures")

    @Test func aChannelKnownByANumberAloneIsUnnamed() {
        #expect(UnnamedChannels.isUnnamed(.canbus("94569")))
        #expect(!UnnamedChannels.isUnnamed(.canbus("coolant_temp")), "the CSV export names it")
        #expect(!UnnamedChannels.isUnnamed(.canbus("")))
        #expect(!UnnamedChannels.isUnnamed(.aux("12")), "only a car's channel comes without a name")
        #expect(!UnnamedChannels.isUnnamed(.rpm))
    }

    @Test func anArchiveHasThemAndItsCSVExportDoesNot() throws {
        let archive = try RCZImporter().importSession(
            at: Self.fixtures.appending(path: "session.rcz"), options: SessionBuilder.Options())
        #expect(UnnamedChannels.count(in: archive) == 2)
        #expect(UnnamedChannels.hasOnlyRawAxes(archive), "x, y and z, and neither lateral nor longitudinal G")
        let notice = try #require(UnnamedChannels.notice(for: archive, namesInCSV: true))
        #expect(notice.hasPrefix("2 channels have no name in this file, only the logger's number."))
        #expect(notice.contains("RaceChrono's CSV export of the same session carries the names."))
        #expect(notice.contains("Lateral G and Longitudinal G"))

        let csv = try FormatDetector.importSession(at: Self.fixtures.appending(path: "racechrono-v3-canbus.csv"))
        #expect(UnnamedChannels.count(in: csv) == 0)
    }

    @Test func aFileWithNamesSaysNothing() throws {
        let csv = try FormatDetector.importSession(at: Self.fixtures.appending(path: "racechrono-v3.csv"))
        #expect(UnnamedChannels.notice(for: csv, namesInCSV: false) == nil)
        #expect(UnnamedChannels.notice(unnamed: 0, rawAxes: false, namesInCSV: true) == nil)
    }

    @Test func theWordsCountAndSayOnlyWhatApplies() throws {
        let one = try #require(UnnamedChannels.notice(unnamed: 1, rawAxes: false, namesInCSV: false))
        #expect(one.hasPrefix("1 channel has no name in this file"))
        #expect(!one.contains("RaceChrono") && !one.contains("accelerometer"))
        let axes = try #require(UnnamedChannels.notice(unnamed: 0, rawAxes: true, namesInCSV: true))
        #expect(axes.hasPrefix("Its accelerometer is in the logger's own axes"))
        #expect(!axes.contains("RaceChrono"), "the CSV's names are about the unnamed channels")
    }

    /// #755: a channel with no name is told apart by its range where it is chosen.
    @Test func aNumberedChannelReadsItsRangeAndANamedOneNothing() {
        let english = Locale(identifier: "en_US")
        let times = (0..<21).map { Double($0) / 20 }
        let numbered = Channel(
            role: .canbus("29001"), name: "canbus_29001", unit: .none, times: times,
            values: times.map { 780 + $0 * 6370 })
        #expect(UnnamedChannels.range(of: numbered, locale: english) == "780 to 7,150 · 20 Hz")
        let fractional = Channel(
            role: .canbus("7"), name: "canbus_7", unit: .none, times: [0], values: [0.125])
        #expect(UnnamedChannels.range(of: fractional, locale: english) == "0.12 to 0.12", "one sample has no rate")
        let named = Channel(role: .rpm, name: "rpm", unit: .none, times: times, values: times)
        #expect(UnnamedChannels.range(of: named, locale: english) == nil)
        let namedCAN = Channel(
            role: .canbus("coolant_temp"), name: "coolant_temp", unit: .none, times: times, values: times)
        #expect(UnnamedChannels.range(of: namedCAN, locale: english) == nil)
        let german = UnnamedChannels.range(of: numbered, locale: Locale(identifier: "de_DE"))
        #expect(german == "780 to 7.150 · 20 Hz", "the system's own number formatting")
    }

    /// #789: of the archive's two numbered channels, the one that moves with the speed is the
    /// likely RPM, and the other — 0 to 11,200, in the thousands too — is not offered for it.
    @Test func theArchivesLikelyRPMIsTheChannelThatFollowsTheSpeed() throws {
        let archive = try RCZImporter().importSession(
            at: Self.fixtures.appending(path: "session.rcz"), options: SessionBuilder.Options())
        #expect(UnnamedChannels.likely(for: .rpm, in: archive) == ["canbus_29001"])
        for column in UnnamedChannels.likely(in: archive).values.joined() {
            #expect(archive.sourceColumns.contains(column), "\(column) is not a column the menu offers")
        }
    }

    @Test func theArchivesNumberedColumnsAreTheOnesWithARange() throws {
        let archive = try RCZImporter().importSession(
            at: Self.fixtures.appending(path: "session.rcz"), options: SessionBuilder.Options())
        let ranges = UnnamedChannels.ranges(in: archive, locale: Locale(identifier: "en_US"))
        // The two numbered channels and the accelerometer's axis, which is in g (#817).
        #expect(ranges.count == 3)
        #expect(ranges["x_acc"] != nil)
        for column in ranges.keys {
            #expect(archive.sourceColumns.contains(column), "\(column) is not a column the menu offers")
        }
        #expect(ranges["speed"] == nil)
    }
}

/// #789: a name the file gives more than one column is listed once, and says what the others are.
@Suite("Repeated column names (#789)")
struct SourceColumnListTests {
    @Test func aRaceChronoExportsThreeSpeedsAndTheMenuListsOne() throws {
        let csv = try FormatDetector.importSession(
            at: UnnamedChannelsTests.fixtures.appending(path: "racechrono-v3.csv"))
        #expect(csv.sourceColumns.filter { $0 == "speed" }.count == 3)
        let unique = SourceColumnList.unique(csv.sourceColumns)
        #expect(unique.filter { $0 == "speed" }.count == 1)
        #expect(unique.count == Set(csv.sourceColumns).count)
        #expect(unique.first == csv.sourceColumns.first, "in the file's order")
        let repeats = SourceColumnList.repeats(in: csv)
        #expect(repeats == ["speed": "3 columns: gps, calc, obd · the first is read"])
        #expect(SourceColumnList.details(in: csv)["speed"] == repeats["speed"])
    }

    @Test func withoutSourcesItCountsThem() {
        #expect(SourceColumnList.description(count: 2, sources: [nil, nil]) == "2 columns · the first is read")
        #expect(SourceColumnList.description(count: 2, sources: ["gps", nil]) == "2 columns · the first is read")
        #expect(SourceColumnList.shortSource("200: obd") == "obd")
        #expect(SourceColumnList.shortSource("calc") == "calc")
    }

    @Test func theArchiveRepeatsNothing() throws {
        let archive = try RCZImporter().importSession(
            at: UnnamedChannelsTests.fixtures.appending(path: "session.rcz"), options: SessionBuilder.Options())
        #expect(SourceColumnList.repeats(in: archive).isEmpty)
        #expect(SourceColumnList.details(in: archive, locale: Locale(identifier: "en_US")).count == 3)
    }

    /// Typing "canbus" in RPM's field once suggested the archive's numbered channels in the file's
    /// order, the brake pressure first, which is the pick the v0.39.0 review recorded. The
    /// suggestions now list the likely channel first, as the menu does.
    @Test func typingOffersTheLikelyChannelFirst() throws {
        let archive = try RCZImporter().importSession(
            at: UnnamedChannelsTests.fixtures.appending(path: "session.rcz"), options: SessionBuilder.Options())
        let columns = SourceColumnList.unique(archive.sourceColumns)
        let inFileOrder = columns.filter { $0.hasPrefix("canbus_") }
        #expect(inFileOrder == ["canbus_94569", "canbus_29001"], "the brake pressure comes first in the file")

        let likely = UnnamedChannels.likely(for: .rpm, in: archive)
        let typed = SourceColumnList.matches(columns, typed: "canbus", likely: likely)
        #expect(typed.likely == ["canbus_29001"])
        #expect(typed.others == ["canbus_94569"])
        #expect(typed.all == ["canbus_29001", "canbus_94569"])
        let hint = { SourceColumnList.likelyHint(for: $0, among: typed.likely, attribute: "RPM") }
        #expect(hint("canbus_29001") == "most likely the RPM")
        #expect(hint("canbus_94569") == nil)
    }

    @Test func theTypedTextNarrowsBothParts() {
        let columns = ["speed", "canbus_3", "canbus_1", "Brake_Front", "canbus_2"]
        let likely = ["canbus_2", "canbus_1", "gone"]
        let all = SourceColumnList.matches(columns, typed: "", likely: likely)
        #expect(all.likely == ["canbus_2", "canbus_1"], "best first, and only columns the file has")
        #expect(all.others == ["speed", "canbus_3", "Brake_Front"], "the rest in the file's order")

        let narrowed = SourceColumnList.matches(columns, typed: "BUS_1", likely: likely)
        #expect(narrowed.likely == ["canbus_1"] && narrowed.others.isEmpty, "case-insensitive, anywhere in the name")
        #expect(SourceColumnList.matches(columns, typed: "brake", likely: likely).all == ["Brake_Front"])
        let unranked = SourceColumnList.matches(columns, typed: "canbus", likely: [])
        #expect(unranked.all == ["canbus_3", "canbus_1", "canbus_2"], "nothing likely: the file's order")

        #expect(SourceColumnList.likelyHint(for: "canbus_1", among: all.likely, attribute: "Gear") == "likely the Gear")
    }

    /// Once a column is mapped the field shows its name, and that name once narrowed the menu to
    /// the column alone: a wrong pick could not be swapped from the menu. It narrows nothing; text
    /// typed over it narrows as before.
    @Test func theMappedColumnsNameNarrowsNothing() {
        let columns = ["speed", "canbus_94569", "canbus_29001"]
        let mapped = SourceColumnList.matches(columns, typed: "canbus_29001", mapped: "canbus_29001", likely: [])
        #expect(mapped.all == columns)
        let typed = SourceColumnList.matches(columns, typed: "canbus_29001", mapped: "speed", likely: [])
        #expect(typed.all == ["canbus_29001"])
        #expect(SourceColumnList.matches(columns, typed: "", mapped: nil, likely: []).all == columns)
    }
}
