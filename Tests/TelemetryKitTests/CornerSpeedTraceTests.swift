import Foundation
import Testing

@testable import TelemetryKit

/// The speed through a corner the Walkthrough draws with axes (#760).
@Suite("Corner speed trace")
struct CornerSpeedTraceTests {
    @Test func theSlowLapIsSlowerAtTheApexThanTheBest() throws {
        let session = CoachingAnalysisTests.session
        let analysis = try #require(
            CoachingAnalysis.analyse(lap: session.laps[1], reference: .sessionBest, in: session))
        let comparison = try #require(analysis.top.first?.corner)
        let trace = CornerSpeedTrace(analysis: analysis, comparison: comparison)
        #expect(!trace.isEmpty)
        // Distances from the apex: braking before it is negative, the exit after it positive.
        #expect(trace.span.contains(0))
        #expect(trace.span.lowerBound < -CoachingFixture.fast.brakePointBeforeApex)
        #expect(trace.span.upperBound > 0)
        for line in [trace.lap, trace.reference] {
            #expect(zip(line, line.dropFirst()).allSatisfy { $0.fromApex < $1.fromApex })
            #expect(line.allSatisfy { trace.span.contains($0.fromApex) })
        }
        // The fixture's minimum speeds, m/s: 15 for the best lap, 13 for the slow one.
        let slowest = try #require(trace.lap.map(\.speed).min())
        let best = try #require(trace.reference.map(\.speed).min())
        #expect(abs(slowest - CoachingFixture.slow.minimumSpeed) < 0.5, "\(slowest)")
        #expect(abs(best - CoachingFixture.fast.minimumSpeed) < 0.5, "\(best)")
        #expect(trace.others.isEmpty)
        // The marks are the analysis's own brake points and slowest points.
        let brake = try #require(trace.marks.first { $0.kind == .brakePoint && $0.isReference })
        let measured = try #require(comparison.reference.brakePointMeters)
        #expect(brake.fromApex == -measured)
        let lapSlowest = try #require(trace.marks.first { $0.kind == .slowest && !$0.isReference })
        #expect(lapSlowest.speed == comparison.lap.minimumSpeed)
        #expect(lapSlowest.fromApex == comparison.lap.minimumSpeedMeters)
        #expect(trace.marks.filter(\.isReference).count == 2)
        #expect(trace.marks.filter { !$0.isReference }.count == 2)
    }

    @Test func otherLapsAreTracedToo() throws {
        let session = CoachingAnalysisTests.session
        let analysis = try #require(
            CoachingAnalysis.analyse(lap: session.laps[1], reference: .sessionBest, in: session))
        let comparison = try #require(analysis.top.first?.corner)
        let other = try #require(LapProfile(lap: session.laps[2], in: session))
        let trace = CornerSpeedTrace(analysis: analysis, comparison: comparison, others: [other])
        #expect(trace.others.count == 1)
        #expect(trace.others[0].count == trace.reference.count)
    }
}
