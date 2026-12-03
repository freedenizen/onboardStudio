import Foundation
import Testing

@testable import ProjectModel

/// Trends ▸ Consistency says why a session has no bar (#760): it drew bars for some sessions and
/// blank slots for the others, with no word why.
@Suite("Consistency without a bar (#760)")
struct LogbookConsistencyNoteTests {
    static let us = Locale(identifier: "en_US")

    func entry(best: Double?, laps: [Double?]) -> LogbookEntry {
        let records = laps.enumerated().map {
            LogbookEntry.LapRecord(number: $0.offset + 1, seconds: $0.element, isComplete: $0.element != nil)
        }
        return LogbookEntry(
            file: .init(path: "/d/x.csv", contentHash: "x", byteCount: 1, importerID: "x"), trackName: "Stadium",
            date: Date(timeIntervalSince1970: 1_700_000_000), laps: records, bestLap: best, bestLapNumber: 1)
    }

    /// The rule is unchanged: three complete laps within 10% of the best.
    @Test func theRuleIsThreeFlyingLapsWithinTenPercent() {
        #expect(LogbookTrends.flyingLapTolerance == 0.10)
        #expect(LogbookTrends.flyingLapsForSpread == 3)
        #expect(LogbookTrends.lapSpread(of: entry(best: 100, laps: [100, 101, 109])) != nil)
        // The third is 11 % slower: two flying laps.
        #expect(LogbookTrends.lapSpread(of: entry(best: 100, laps: [100, 101, 111])) == nil)
        #expect(LogbookTrends.lapSpread(of: entry(best: 100, laps: [100, nil, 102])) == nil)
        #expect(LogbookTrends.lapSpread(of: entry(best: nil, laps: [])) == nil)
    }

    @Test func theNoteCountsTheSessionsWithoutABar() {
        #expect(LogbookTrends.missingSpreadNote(missing: 0) == nil)
        #expect(
            LogbookTrends.missingSpreadNote(missing: 1, locale: Self.us)
                == "No bar for 1 session: a session needs three flying laps (within 10% of its best).")
        #expect(
            LogbookTrends.missingSpreadNote(missing: 3, locale: Self.us)
                == "No bar for 3 sessions: a session needs three flying laps (within 10% of its best).")
    }

    /// The figures in the words are the rule's, not a second copy of them.
    @Test func theNoteSaysTheRulesOwnNumbers() {
        let stricter = LogbookTrends.missingSpreadNote(missing: 2, tolerance: 0.05, needed: 4, locale: Self.us)
        #expect(stricter?.contains("four flying laps (within 5%") == true)
        #expect(LogbookTrends.spreadCaption(tolerance: 0.07, locale: Self.us).contains("within 7% of the best"))
        #expect(LogbookTrends.spreadCaption(locale: Self.us).contains("within 10% of the best"))
        #expect(LogbookTrends.noSpreadNote(locale: Self.us).contains("three flying laps (within 10% of its best)"))
    }

    /// The percentage is the system's, as the region writes it: no space in English, one in French.
    @Test func thePercentageIsWrittenAsTheRegionWritesIt() {
        #expect(LogbookTrends.percent(0.10, locale: Self.us) == "10%")
        let french = LogbookTrends.percent(0.10, locale: Locale(identifier: "fr_FR"))
        #expect(french.hasPrefix("10") && french.hasSuffix("%") && french != "10%", "\(french)")
    }

    @Test func aBarlessSessionsMarkNamesItAndWhy() {
        #expect(LogbookTrends.missingSpreadLabel(session: "3 Dec") == "Session 3 Dec: fewer than three flying laps")
    }
}
