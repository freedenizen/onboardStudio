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

    /// The edges are measured by themselves along the lap Track Edges… draws, with poor GPS in every session too.
    @Test func withPoorGPSInAllTheBestLapIsStillTheOneMeasuredAlongAndDrawn() throws {
        let entries = [
            Self.entry(added: 1, best: 104, hertz: 1), Self.entry(added: 2, best: 101, hertz: 1),
            Self.entry(added: 3, best: 103, hertz: 1),
        ]
        let sheet = try Self.sessions(entries)
        #expect(try Plan.due(entries).map(\.sessions) == [sheet])
        #expect(sheet.reference == entries[1] && sheet.others.isEmpty && !sheet.areSound)
        #expect(!sheet.leaveOutTheBest, "it is the best lap here, as the sheet says")
    }

    /// Whether they are measured by themselves, on the sheet's opening, by Measure Again or on a satellite picture (#963):
    /// one file is read, that of the lap drawn, and a refusal is noted of the same session.
    @Test func withPoorGPSInAllEveryWayOfMeasuringReadsTheLapThatIsDrawn() throws {
        let entries = [
            Self.entry(added: 1, best: 104, hertz: 1), Self.entry(added: 2, best: 101, hertz: 1),
            Self.entry(added: 3, best: 103, hertz: 1),
        ]
        let due = try #require(try Plan.due(entries).first)
        let sheet = try Self.sessions(entries)
        for sessions in [due.sessions, sheet] {
            var read: [UUID] = []
            let reading = EdgeMeasurement.Laps.read(sessions) { entry in
                read.append(entry.id)
                return PaintedCircuit().session()
            }
            #expect(read == [entries[1].id])
            #expect(try reading.laps?.get().areSound == false)
            #expect(due.note(of: .unclear, from: reading)?.session == sessions.newest.id)
        }
    }

    /// Only the one measured along has a say then, so a slower one added since would be the same measuring again.
    @Test func withPoorGPSInAllOnlyAnotherBestLapIsSomethingNew() throws {
        let tried = [Self.entry(added: 1, best: 101, hertz: 1), Self.entry(added: 2, best: 103, hertz: 1)]
        let due = try #require(try Plan.due(tried).first)
        let whole = EdgeMeasurement.Reading(laps: .failure(.noLap), isWhole: true)
        let note = try #require(due.note(of: .unclear, from: whole))
        #expect(note.session == tried[0].id, "the one that was measured along")
        let notes = [Plan.sonoma: note]
        #expect(try Plan.due(tried, notes: notes).isEmpty)

        let slower = tried + [Self.entry(added: 3, best: 109, hertz: 1)]
        #expect(try Plan.due(slower, notes: notes).isEmpty)
        #expect(EdgeMeasurementPlan.isWanted(due, now: try Plan.due(slower)), "nor is what is being measured dropped")

        let quicker = tried + [Self.entry(added: 3, best: 99, hertz: 1)]
        #expect(try Plan.due(quicker, notes: notes).map(\.sessions.reference) == [quicker[2]])
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Plan.due(quicker)))

        // However slow: it is then the only one that counts.
        let sound = tried + [Self.entry(added: 3, best: 109, hertz: 20)]
        #expect(try Plan.due(sound, notes: notes).map(\.sessions.reference) == [sound[2]])
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Plan.due(sound)))
        // The same session, its GPS found good after all, bears out what its laps say.
        var rated = tried
        rated[0].gps = GPSQuality(rateHertz: 20, precisionMeters: 1)
        #expect(!EdgeMeasurementPlan.isWanted(due, now: try Plan.due(rated)))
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

    /// Any session with a say, and not only the best and the newest: its laps are in what was measured.
    @Test func whatWasMeasuredWithASessionThatIsGoneIsNotKept() throws {
        let entries = [
            Self.entry(added: 1, best: 101, hertz: 20), Self.entry(added: 2, best: 105, hertz: 20),
            Self.entry(added: 3, best: 103, hertz: 20),
        ]
        let due = try #require(try Plan.due(entries).first)
        #expect(due.sessions.reference == entries[0] && due.sessions.newest == entries[2])
        func isWanted(_ now: [LogbookEntry]) throws -> Bool {
            let next = try Plan.due(now)
            // One that is not wanted is tried again, as another.
            #expect((next.first?.attempt == due.attempt) == EdgeMeasurementPlan.isWanted(due, now: next))
            return EdgeMeasurementPlan.isWanted(due, now: next)
        }
        #expect(try isWanted(entries))
        #expect(try !isWanted([entries[0], entries[2]]), "removed")
        var moved = entries
        moved[1].configuration = "Club"
        #expect(try !isWanted(moved), "of another configuration after all")
        var rated = entries
        rated[1].gps = GPSQuality(rateHertz: 1, precisionMeters: 1)
        #expect(try !isWanted(rated), "its GPS found poor")
        var noted = entries
        noted[1].notes = "Windy"
        #expect(try isWanted(noted), "what is written on it changes nothing")
    }

    @Test func onlyTheNewestCountAndTheBestAlways() throws {
        let count = EdgeMeasurementPlan.mostSessions + 5
        let entries = (0..<count).map { Self.entry(added: Double($0), best: 100 + Double($0)) }
        let sessions = try Self.sessions(entries)
        #expect(sessions.reference == entries[0])
        #expect(sessions.others == entries.suffix(EdgeMeasurementPlan.mostSessions).reversed(), "and the best besides")
        // The best among the newest is one of them.
        let recent = Array(entries.reversed().enumerated()).map { Self.entry(added: Double($0), best: $1.bestLap) }
        #expect(try Self.sessions(recent).others.count == EdgeMeasurementPlan.mostSessions - 1)
    }
}
