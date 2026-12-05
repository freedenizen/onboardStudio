import Foundation
import Testing

@testable import TelemetryKit

/// The Walkthrough's heading names the other lap once (#760): "against Thunderhill, 23 Aug 2026,
/// lap 3 (Lap 3, 1:43.20)" said the lap twice.
@Suite("Coaching headline")
struct CoachingHeadlineTests {
    static let session = CoachingAnalysisTests.session

    /// Your own best lap: the phrase does not say which lap it was, so the parenthesis does.
    @Test func yourBestLapIsNamedInTheParenthesis() throws {
        let session = Self.session
        let analysis = try #require(
            CoachingAnalysis.analyse(lap: session.laps[1], reference: .sessionBest, in: session))
        let headline = analysis.headline(lapNumber: 2, units: .metric)
        #expect(headline.contains("against your session best (\(analysis.reference.label), "), "\(headline)")
    }

    /// A lap of the same session chosen by number: "against lap 1 (0:44.10)", not "(Lap 1, …)".
    @Test func aChosenLapIsNamedOnce() throws {
        let session = Self.session
        let analysis = try #require(CoachingAnalysis.analyse(lap: session.laps[1], reference: .lap(1), in: session))
        let headline = analysis.headline(lapNumber: 2, units: .metric)
        let time = TimeParsing.lapTimeString(analysis.reference.duration, decimals: 2)
        #expect(headline.contains("against lap 1 (\(time)): "), "\(headline)")
        #expect(!headline.contains("Lap 1,"), "\(headline)")
    }

    /// Another session's lap: the phrase names the circuit, the day and the lap; the parenthesis
    /// keeps the time alone.
    @Test func anotherSessionsLapIsNamedOnce() throws {
        let session = Self.session
        let other = CoachingFixture.session(drivings: Array(repeating: CoachingFixture.fast, count: 3))
        let lap = try #require(LapProfile(lap: session.laps[1], in: session))
        let reference = try #require(LapProfile(lap: other.laps[2], in: other))
        #expect(reference.label == "Lap 3")
        let analysis = try #require(
            CoachingAnalysis.analyse(
                lap: lap, in: session, reference: reference, referencePhrase: "Thunderhill, 23 Aug 2026, lap 3",
                sameSession: false))
        let headline = analysis.headline(lapNumber: 2, units: .metric)
        let time = TimeParsing.lapTimeString(reference.duration, decimals: 2)
        #expect(headline.contains("against Thunderhill, 23 Aug 2026, lap 3 (\(time)): "), "\(headline)")
        #expect(!headline.contains("Lap 3,"), "\(headline)")
    }

    /// A spliced reference keeps its label: "the rolling lap" does not say "Fastest rolling lap".
    @Test func aSplicedReferenceKeepsItsLabel() throws {
        let session = CoachingReferenceTests.straddling
        let analysis = try #require(
            CoachingAnalysis.analyse(lap: session.laps[1], reference: .fastestRolling, in: session))
        #expect(analysis.reference.isSpliced)
        let headline = analysis.headline(lapNumber: 2, units: .metric)
        #expect(headline.contains("against the rolling lap (Fastest rolling lap, "), "\(headline)")
    }

    @Test func aLabelIsFoundAsWholeWordsInAnyCase() {
        #expect(CoachingAnalysis.phrase("Sonoma, 23 Aug 2026, lap 3", names: "Lap 3"))
        #expect(CoachingAnalysis.phrase("lap 3 of the day", names: "Lap 3"))
        #expect(!CoachingAnalysis.phrase("Sonoma, 23 Aug 2026, lap 31", names: "Lap 3"))
        #expect(!CoachingAnalysis.phrase("Sonoma, 23 Aug 2026, lap 13, lap 31", names: "Lap 3"))
        #expect(CoachingAnalysis.phrase("lap 31 or lap 3", names: "Lap 3"))
        #expect(!CoachingAnalysis.phrase("your best lap", names: "Lap 4"))
        #expect(!CoachingAnalysis.phrase("anything", names: ""))
    }
}
