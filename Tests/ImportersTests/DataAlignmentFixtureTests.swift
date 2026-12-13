import Foundation
import Testing

@testable import Importers
@testable import TelemetryKit

/// Line Up with… on the files the app's tests add (#562, #842): a pair long enough to line up, and
/// the two-second RaceChrono pair a first-time user was told matched perfectly.
@Suite("Lining up the fixture data files (#842)")
struct DataAlignmentFixtureTests {
    static func session(_ name: String) throws -> TelemetrySession {
        try FormatDetector.importSession(at: try Fixtures.url(name))
    }

    /// The ECU's second 0 is the logger's second 17.5 (`Scripts/make-line-up-fixtures.py`).
    @Test func theLineUpPairLinesUpByRPM() throws {
        let logger = try Self.session(".line-up/line-up-logger.csv")
        let ecu = try Self.session(".line-up/line-up-ecu.csv")
        #expect(DataAlignment.sharedRoles(logger, ecu) == [.rpm, .throttle])
        let result = try #require(DataAlignment.align(ecu, to: logger))
        #expect(result.role == .rpm)
        #expect(abs(result.begins - 17.5) < 0.1)
        #expect(result.overlap > 55)
        #expect(result.isConfident)
    }

    /// Two seconds that only climb: nothing they share could place one against the other, and a
    /// match forced by RPM all the same is not trusted.
    @Test func theTwoSecondRaceChronoPairIsNotLinedUp() throws {
        let first = try Self.session("racechrono-v3.csv")
        let second = try Self.session("racechrono-v3-noisy.csv")
        let shared = DataAlignment.sharedRoles(first, second)
        for role: ChannelRole in [.aux("fix_type"), .aux("fragment_id"), .aux("satellites"), .aux("elapsed_time")] {
            #expect(!shared.contains(role), "\(role.identifier) offered")
        }
        if let forced = DataAlignment.align(second, to: first, by: .rpm) {
            #expect(!forced.isConfident)
            #expect(!forced.hasEnoughOverlap)
        }
    }
}
