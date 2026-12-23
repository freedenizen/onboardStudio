import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// Which of a circuit's sessions its edges are measured from (#956).
@Suite("The sessions edges are measured from (#956)")
struct EdgeSessionsTests {
    typealias Plan = EdgeMeasurementPlanTests

    /// `hertz` positions a second: under five is poor, by the defaults of Settings ▸ GPS.
    static func entry(added: Double, best: Double?, hertz: Double? = nil) -> LogbookEntry {
        var entry = Plan.entry(Plan.sonoma, added: added, best: best)
        entry.gps = hertz.map { GPSQuality(rateHertz: $0, precisionMeters: 1) }
        return entry
    }

    static func sessions(_ entries: [LogbookEntry], gps: GPSQuality.Options = .init()) throws
        -> EdgeMeasurementPlan.Sessions
    {
        try #require(EdgeMeasurementPlan.sessions(at: Plan.sonoma, in: entries, gps: gps))
    }

    @Test func theBestLapIsMeasuredAlongAndEverySessionCounts() throws {
        let entries = [
            Self.entry(added: 1, best: 104), Self.entry(added: 2, best: 101, hertz: 20),
            Self.entry(added: 3, best: 103, hertz: 20),
        ]
        let sessions = try Self.sessions(entries)
        #expect(sessions.reference == entries[1] && sessions.others == [entries[2], entries[0]])
        #expect(sessions.newest == entries[2] && sessions.areSound && !sessions.leaveOutTheBest)
        #expect(try Plan.due(entries).map(\.sessions) == [sessions])
    }

    @Test func otherPlacesAndSessionsWithNoLapDoNotCount() throws {
        let here = Self.entry(added: 1, best: 104)
        var course = Self.entry(added: 5, best: 40)
        course.course = CourseTag(name: "Autocross")
        let others = [
            Plan.entry(Plan.sonoma, "Club", added: 2, best: 60), Plan.entry(Plan.silverstone, added: 3, best: 90),
            Self.entry(added: 4, best: nil), course, Plan.entry(nil, added: 6, best: 50),
        ]
        let sessions = try Self.sessions([here] + others)
        #expect(sessions.reference == here && sessions.others.isEmpty && sessions.newest == here)
        #expect(EdgeMeasurementPlan.sessions(at: Plan.sonoma, in: others) == nil)
    }

    /// Added last and the quickest of the day, but a line metres off the road finds edges that are not the road's.
    @Test func aSessionWithPoorGPSDoesNotCountWhileAnotherDoes() throws {
        let entries = [
            Self.entry(added: 1, best: 104, hertz: 20), Self.entry(added: 2, best: 103),
            Self.entry(added: 3, best: 101, hertz: 1),
        ]
        let sessions = try Self.sessions(entries)
        #expect(sessions.reference == entries[1], "one nobody has rated counts")
        #expect(sessions.others == [entries[0]] && sessions.newest == entries[1] && sessions.areSound)
        #expect(sessions.leaveOutTheBest, "so that the sheet does not call it the best lap here")
        #expect(try Plan.due(entries).first?.sessions == sessions)
        // By the driver's own thresholds, where they have some.
        var lenient = GPSQuality.Options()
        lenient.poorRateHertz = 0.5
        #expect(try Self.sessions(entries, gps: lenient).reference == entries[2])
    }

    @Test func withPoorGPSInAllTheNewestIsMeasuredAlongAsBefore() throws {
        let entries = [Self.entry(added: 1, best: 101, hertz: 1), Self.entry(added: 2, best: 103, hertz: 1)]
        let due = try #require(try Plan.due(entries).first)
        #expect(due.sessions.reference == entries[1] && due.sessions.others.isEmpty && !due.sessions.areSound)
        // The sheet goes on drawing the best lap there is.
        let sessions = try Self.sessions(entries)
        #expect(sessions.reference == entries[0] && !sessions.areSound && !sessions.leaveOutTheBest)
    }

    /// Slower and added later: not the one measured along, and still something new to try a refused photo with.
    @Test func anotherSessionThatCountsIsSomethingNew() throws {
        let tried = [Self.entry(added: 1, best: 101)]
        let notes = [Plan.sonoma: EdgeNote(session: tried[0].id, picture: "a.jpg", refusal: .unclear)]
        #expect(try Plan.due(tried, notes: notes).isEmpty)
        #expect(try Plan.due(tried + [Self.entry(added: 2, best: 109, hertz: 1)], notes: notes).isEmpty)
        let more = tried + [Self.entry(added: 2, best: 109)]
        let due = try #require(try Plan.due(more, notes: notes).first)
        #expect(due.sessions.reference == tried[0] && due.sessions.newest == more[1])
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Plan.due(tried)), "nor is one measured without it kept")
    }

    @Test func onlyTheNewestCountAndTheBestAlways() throws {
        let count = EdgeMeasurementPlan.mostSessions + 5
        let entries = (0..<count).map { Self.entry(added: Double($0), best: 100 + Double($0)) }
        let sessions = try Self.sessions(entries)
        #expect(sessions.reference == entries[0])
        #expect(sessions.others == entries.suffix(EdgeMeasurementPlan.mostSessions - 1).reversed())
    }
}
