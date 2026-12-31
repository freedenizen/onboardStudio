import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// What a video with traffic marks of its own is asked, and what each answer makes of it and its session (#937).
@Suite("Traffic marks of an old video (#937)")
struct TrafficQuestionTests {
    private static let (here, there) = (TrafficSpan(start: 10, end: 20), TrafficSpan(start: 30, end: 40, kind: .flag))

    private func entry(_ marks: [TrafficSpan]? = nil) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/laps.csv", contentHash: "a", byteCount: 1, importerID: "racerender-csv"), date: Date(),
            car: "Red")
        entry.coaching = marks.map { CoachingSettings(dataInputID: InputID(entry.id), traffic: $0) }
        return entry
    }

    /// An old video of `entry` with `own` marked in it.
    private func video(of entry: LogbookEntry, own: [TrafficSpan] = [], laps: [LapMark] = []) -> Project {
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.legacyOwnTraffic) = (entry.id, true)
        let input = Input(label: "laps", source: MediaReference(path: "/laps.csv"), kind: .data(settings))
        var project = Project(inputs: [input])
        if !own.isEmpty || !laps.isEmpty {
            project.coaching = CoachingSettings(
                dataInputID: input.id, lap: 3, reference: .fastestRolling, traffic: own,
                dismissedTraffic: [.init(start: 1, end: 2)], lapMarks: laps)
        }
        return project
    }

    private func asked(_ project: Project, _ entry: LogbookEntry) -> TrafficQuestion? {
        project.trafficQuestion { $0 == entry.id ? entry : nil }
    }

    @Test func itIsAskedOnceTheTwoDiffer() {
        let nothing = entry()
        #expect(asked(video(of: nothing), nothing) == nil, "nothing is marked in either")
        var again = Self.here
        again.id = UUID()
        let same = entry([again])
        #expect(asked(video(of: same, own: [Self.here]), same) == nil, "the same corner, marked in each")

        let marked = entry([Self.there])
        let first = asked(video(of: marked), marked)
        #expect(first?.sessions == [Self.there] && first?.own.isEmpty == true && first?.canSave == false)
        let both = asked(video(of: marked, own: [Self.here]), marked)
        #expect(both?.own == [Self.here] && both?.sessions == [Self.there] && both?.canSave == true)
        let alone = asked(video(of: nothing, own: [Self.here]), nothing)
        #expect(alone?.sessions.isEmpty == true && alone?.canSave == true)
        // The same stretch as something else is another mark.
        let flag = entry([TrafficSpan(start: 10, end: 20, kind: .flag)])
        #expect(asked(video(of: flag, own: [Self.here]), flag) != nil)
    }

    @Test func itIsNotAskedOfWhatFollowsOrIsNoSessions() {
        let marked = entry([Self.there])
        var project = video(of: marked)
        #expect(project.trafficQuestion { _ in nil } == nil, "the Logbook has no such session")
        project.inputs[0].changeDataSettings { $0.mappingDetached = true }
        #expect(asked(project, marked) == nil && project.ownTraffic(of: project.inputs[0].id) { _ in marked } == nil)
        project.inputs[0].changeDataSettings { ($0.mappingDetached, $0.legacyOwnTraffic) = (false, false) }
        #expect(asked(project, marked) == nil)
        project.inputs[0].changeDataSettings { ($0.legacyOwnTraffic, $0.logbookEntryID) = (true, nil) }
        #expect(asked(project, marked) == nil)
    }

    /// A file from before the marks were the session's opens with its own, and is asked; one from now follows.
    @Test func aFileOfAnEarlierVersionIsAsked() throws {
        let marked = entry([Self.there])
        var project = video(of: marked, own: [Self.here])
        project.inputs[0].changeDataSettings { $0.legacyOwnTraffic = false }
        #expect(asked(try Project.decode(project.encoded()), marked) == nil)
        project.schemaVersion = 25
        let old = try Project.decode(project.encoded())
        #expect(old.traffic(for: old.inputs[0].id) == [Self.here] && asked(old, marked)?.own == [Self.here])
    }

    /// Answered, it is not asked again, by Undo or by opening the file; what there is to change over is still said.
    @Test func theAnswerIsARecord() throws {
        let marked = entry([Self.there])
        let old = video(of: marked)
        var project = old
        project.answerTrafficQuestion(marked.id)
        #expect(asked(project, marked) == nil && project.answeredTraffic == [marked.id])
        #expect(project.ownTraffic(of: project.inputs[0].id) { _ in marked } != nil)
        #expect(asked(old.keepingRecords(of: project), marked) == nil, "Undo asks again")
        #expect(try Project.decode(project.encoded()).answeredTraffic == [marked.id])
        #expect(try Project.decode(old.encoded()).answeredTraffic.isEmpty)
    }

    /// Both halves of a split file follow, and the session's marks are what they are read with.
    @Test func itFollowsWithTheSessionsMarks() throws {
        let marked = entry([Self.there])
        let lap = LapMark(time: 5, reason: .flag)
        var project = video(of: marked, own: [Self.here], laps: [lap])
        var half = project.inputs[0]
        half.id = InputID(UUID())
        project.inputs.append(half)
        let question = try #require(asked(project, marked))
        #expect(question.inputs == project.inputs.map(\.id))
        project.useSessionTraffic(question, marks: question.sessions, took: false)
        #expect(project.inputs.allSatisfy { project.traffic(for: $0.id) == [Self.there] })
        #expect(project.inputs.allSatisfy { project.marksSession(of: $0.id) == marked.id })
        // The comparison is the video's own, and laps nobody took are not lost.
        #expect(project.coaching?.lap == 3 && project.coaching?.reference == .fastestRolling)
        #expect(project.coaching?.lapMarks == [lap] && asked(project, marked) == nil)
        #expect(project.followTraffic { _ in [Self.there] }.isEmpty)
    }

    @Test func theSessionTakesWhatTheVideoHas() throws {
        var marked = entry([Self.there])
        let project = video(of: marked, own: [Self.here], laps: [LapMark(time: 5, reason: .flag)])
        let question = try #require(asked(project, marked))
        #expect(question.ownLaps == project.coaching?.lapMarks)
        let settings = try #require(project.coaching)
        marked.takeMarks(of: settings, lapsAreIts: true, in: nil)
        #expect(marked.traffic == [Self.here] && marked.lapMarks.isEmpty, "laps need the session's file")
        #expect(marked.coaching?.dismissedTraffic == settings.dismissedTraffic)
        #expect(marked.coaching?.lap == nil && marked.coaching?.reference == .sessionBest, "what it is coached with")
        var after = project
        after.useSessionTraffic(question, marks: marked.traffic, took: true)
        #expect(after.traffic(for: after.inputs[0].id) == project.traffic(for: project.inputs[0].id))
        #expect(after.coaching?.lapMarks.isEmpty == true)

        // A session that nobody has coached has the lap and the comparison too, by the numbers the video has.
        var fresh = entry()
        fresh.takeMarks(of: settings, lapsAreIts: true, in: nil)
        #expect(
            fresh.coaching?.lap == 3 && fresh.coaching?.reference == .fastestRolling && fresh.traffic == [Self.here])
        var others = entry()
        others.takeMarks(of: settings, lapsAreIts: false, in: nil)
        #expect(others.coaching?.lap == nil && others.traffic == [Self.here])
    }

    /// Both parts of a file split in the video follow. The part that had none of the marks reads them from then on.
    @Test func bothPartsOfASplitFileReadWhatIsSaved() throws {
        let nothing = entry()
        var project = video(of: nothing, own: [Self.here])
        var half = project.inputs[0]
        half.id = InputID(UUID())
        project.inputs.append(half)
        #expect(project.traffic(for: half.id).isEmpty)
        let question = try #require(asked(project, nothing))
        project.useSessionTraffic(question, marks: [Self.here], took: true)
        #expect(question.inputs.count == 2 && project.traffic(for: half.id) == [Self.here])
    }

    /// Laps left out are no part of the picture, and follow the corners: they are not saved past the session's own.
    @Test func lapsLeftOutAreOfferedOnTheirOwn() {
        let laps = [LapMark(time: 5, reason: .flag)]
        let nothing = entry()
        #expect(asked(video(of: nothing, laps: laps), nothing)?.canSave == true)
        let marked = entry([Self.there])
        #expect(asked(video(of: marked, laps: laps), marked)?.canSave == false)
        var has = entry()
        has.lapMarks = laps
        #expect(asked(video(of: has, laps: laps), has) == nil)
    }

    @Test func whatIsPutBackIsWhatIsStillThere() {
        let before = entry([Self.there])
        var made = before
        made.takeMarks(
            of: CoachingSettings(dataInputID: InputID(before.id), traffic: [Self.here]), lapsAreIts: false, in: nil)
        var back = made
        #expect(back.putBack(before, after: made) && back == before)
        // Another lap chosen since stays.
        var chosen = made
        chosen.coaching?.lap = 7
        #expect(chosen.putBack(before, after: made) && chosen.traffic == [Self.there] && chosen.coaching?.lap == 7)
        // Marks made since are nobody's to take back.
        var marked = made
        marked.coaching?.traffic.append(Self.there)
        let since = marked
        #expect(!marked.putBack(before, after: made) && marked == since)
    }
}
