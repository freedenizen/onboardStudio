import Foundation
import Testing

@testable import TelemetryKit

/// The help tags of the best, optimal and fastest rolling laps (#761). The guide's heading their
/// help button opens is checked with the other help topics (`GuideTopicTests`).
@Suite("Lap terms")
struct LapTermTests {
    @Test("each is one sentence, in sentence case with no full stop, as a help tag is")
    func oneSentence() {
        for term in LapTerm.allCases {
            for noun in ["lap", "run"] {
                let help = term.help(noun: noun)
                #expect(help.first?.isUppercase == true, "\(help)")
                #expect(!help.hasSuffix("."), "\(help)")
                #expect(!help.contains(". "), "more than one sentence: \(help)")
            }
        }
    }

    @Test("they say what the review asked them to: spliced sectors, a stretch starting anywhere")
    func words() {
        #expect(LapTerm.optimal.help().contains("best sector of each lap spliced together"))
        #expect(LapTerm.fastestRolling.help().contains("starting anywhere"))
        #expect(LapTerm.fastestRolling.help().contains("quicker than any timed lap"))
    }

    @Test("a session in runs is told of runs, not laps")
    func runs() {
        #expect(!LapTerm.best.help(noun: "run").contains("lap"))
        #expect(!LapTerm.optimal.help(noun: "run").contains("lap"))
    }
}
