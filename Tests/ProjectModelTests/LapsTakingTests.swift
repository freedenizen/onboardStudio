import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// Which data files of a video are offered their session's laps, and what becomes of one that takes them (#934).
@Suite("Taking the Logbook's laps (#934)")
struct LapsTakingTests {
    static let line = LapLineSpec(latitude: 39.5, longitude: -122.3)

    static func session(timed: Bool = true) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/a/run1.csv", contentHash: "a", byteCount: 1, importerID: "x"))
        entry.lapTiming = timed ? .own(line, sectors: SectorSpec(mode: .equalDistance, count: 4)) : nil
        return entry
    }

    static func project(of session: LogbookEntry, _ change: (inout DataInputSettings) -> Void = { _ in }) -> Project {
        var settings = DataInputSettings()
        settings.logbookEntryID = session.id
        settings.lapLine = LapLineSpec(latitude: 39.6, longitude: -122.3)
        change(&settings)
        return Project(inputs: [
            Input(label: "d", source: MediaReference(path: "run1.csv"), kind: .data(settings))
        ])
    }

    private func isOffered(
        _ project: Project, _ session: LogbookEntry?, setup: SessionLapSetup?, isItsFile: Bool = true
    ) -> Bool {
        project.canTakeLaps(of: project.inputs[0].id, from: session, setup: setup, isItsFile: isItsFile)
    }

    @Test func aFileWithLapsOfItsOwnIsOfferedItsSessions() {
        let session = Self.session()
        #expect(isOffered(Self.project(of: session), session, setup: SessionLapSetup(of: session, definition: nil)))
    }

    /// Before every other rule: one that follows has nothing to take, with or without a session or a line.
    @Test func aFollowerIsNot() {
        let session = Self.session()
        let follower = Self.project(of: session) { $0.followsLogbookLaps = true }
        let setup = SessionLapSetup(of: session, definition: nil)
        #expect(!isOffered(follower, session, setup: setup))
        #expect(!isOffered(follower, Self.session(timed: false), setup: nil))
        #expect(!isOffered(follower, nil, setup: nil))
    }

    @Test func eachOtherRuleAloneRefusesIt() throws {
        let session = Self.session()
        let setup = try #require(SessionLapSetup(of: session, definition: nil))
        let project = Self.project(of: session)
        #expect(!isOffered(project, nil, setup: setup), "the Logbook does not have it")
        #expect(!isOffered(project, Self.session(), setup: setup), "another session")
        #expect(!isOffered(Self.project(of: session) { $0.logbookEntryID = nil }, session, setup: setup))
        var untimed = session
        untimed.lapTiming = nil
        #expect(!isOffered(project, untimed, setup: setup), "nothing times it")
        #expect(!isOffered(project, session, setup: setup, isItsFile: false), "another file")
        #expect(!isOffered(project, session, setup: nil), "its circuit cannot be read")
        #expect(!project.canTakeLaps(of: InputID(), from: session, setup: setup, isItsFile: true))
    }

    @Test func takingThemReadsTheFileAsTheLogbookDoes() throws {
        let session = Self.session()
        let setup = try #require(SessionLapSetup(of: session, definition: nil))
        var project = Self.project(of: session) {
            ($0.legacyFirstLap, $0.legacyFirstRecordingOnly) = (true, true)
            ($0.legacyCornersPerLap, $0.legacyCornersOnlyDropped) = (true, true)
            ($0.legacyExactDistances, $0.legacyNumberedChannels) = (true, true)
        }
        var other = project.inputs[0]
        other.id = InputID()
        project.inputs.append(other)
        project.useLogbookLaps(project.inputs[0].id, setup: setup)
        let settings = try #require(project.inputs[0].dataSettings)
        #expect(settings.followsLogbookLaps && settings.lapLine == Self.line && settings.sectors.count == 4)
        #expect(!settings.legacyFirstLap && !settings.legacyFirstRecordingOnly)
        #expect(!settings.legacyCornersPerLap && !settings.legacyCornersOnlyDropped)
        #expect(settings.legacyExactDistances && settings.legacyNumberedChannels, "about something else")
        #expect(project.inputs[1] == other, "that file only")
        let saved = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        #expect(saved == project)
    }
}

/// The words of the question, one sentence to a line (#934).
@Suite("What taking the Logbook's laps asks (#934)")
struct LapsQuestionWordingTests {
    private func lines(_ change: (inout LapsQuestion) -> Void) -> [String] {
        var question = LapsQuestion()
        change(&question)
        let all = LapsFollowingWording.words(question, file: "run1.csv", session: "Sonoma, 14 June")
            .split(separator: "\n").map(String.init)
        #expect(all.first == "“run1.csv” is the Logbook's session Sonoma, 14 June. Following it changes this video:")
        #expect(all.last == "From then on the video follows the Logbook. Edit ▸ Undo gives back what it had.")
        return Array(all.dropFirst().dropLast())
    }

    private func laps(
        _ was: Int, _ best: Double?, _ now: Int, _ newBest: Double?, same: LapsQuestion.Same? = nil
    ) -> (inout LapsQuestion) -> Void {
        {
            $0.timing = .circuit
            $0.same = same
            $0.laps = .init(
                was: .init(TimedLaps(count: was, best: best)), now: .init(TimedLaps(count: now, best: newBest)))
        }
    }

    @Test func theLaps() {
        #expect(
            lines(laps(17, 119, 18, 118.4)) == [
                "It has 18 laps in place of 17, timed by the circuit's line, "
                    + "and the best is 1:58.40 in place of 1:59.00."
            ])
        #expect(
            lines(laps(0, nil, 1, 90)) == [
                "It has 1 lap, timed by the circuit's line, the best 1:30.00. It had no whole ones."
            ])
        #expect(
            lines(laps(3, 90, 0, nil)) == [
                "It has no whole laps in place of 3 laps, timed by the circuit's line."
            ])
        #expect(
            lines(laps(3, 90, 3, 90, same: .otherMoments)) == [
                "It has 3 laps as before, timed by the circuit's line, and they begin at other moments."
            ])
        #expect(
            lines(laps(3, 90, 3, 90, same: .renumbered)) == [
                "It has 3 laps as before, timed by the circuit's line, with other numbers."
            ])
    }

    @Test func theLapsItNames() {
        let two = lines { $0.named = [.init(use: .coached, was: 5, now: 6), .init(use: .compared, was: 1, now: nil)] }
        #expect(two == ["Lap 5 is lap 6. Lap 1 is not there any more, so Compare Laps takes the best lap."])
        let many = lines { question in
            question.named = [3, 5, 8].map { .init(use: .compared, was: $0, now: $0 + 1) }
            question.exported = .init(was: 3...5, now: 4...6)
        }
        #expect(
            many == [
                "The laps it names are the same ones under other numbers.",
                "The export is of laps 4 to 6 in place of laps 3 to 5.",
            ])
    }

    @Test func everythingElse() {
        #expect(lines { $0.readsOn = true } == ["What was recorded after the pause is read too."])
        let gates = SectorSpec(
            mode: .manual, lines: [LapsTakingTests.line, LapsTakingTests.line, LapsTakingTests.line])
        #expect(
            lines { $0.sectors = .init(was: SectorSpec(), now: gates) }
                == ["Each lap is divided by 3 gates in place of 3 equal parts."])
        #expect(
            lines { $0.sectors = .init(was: gates, now: gates) }
                == ["Each lap is divided by 3 gates as before, at other places."])
        #expect(
            lines { $0.turns = .init(count: .init(was: 12, now: 11), namesGone: 4) }
                == ["The map numbers 11 corners in place of 12, and the 4 names this video has for its turns go."])
        let kept = lines {
            $0.turns = .init(count: .init(was: 12, now: 12), namesGone: 1)
            $0.turns?.canBeSaved = true
        }
        #expect(
            kept == [
                "The name this video has for its turns goes. To keep it, choose Save Start/Finish, Sectors and Corner "
                    + "Names for This Track first."
            ])
        #expect(lines { $0.circuit = .init(was: nil, now: "Sonoma") } == ["Its circuit is Sonoma."])
        #expect(lines { $0.edges = .gone } == ["The track edges this video has go, as the circuit has none."])
        let reference = lines {
            $0.reference = .init(was: .init(number: 2, seconds: 90), now: .init(number: 3, seconds: 90))
            $0.referenceSession = "Sonoma, 1 May"
        }
        #expect(
            reference == ["Coaching reads it against lap 3 (1:30.00) of Sonoma, 1 May in place of lap 2 (1:30.00)."])
        #expect(
            lines { $0.personalBest = .init(was: nil, now: .init(seconds: 90)) }
                == ["The personal best it draws is 1:30.00. It had none."])
    }

    /// One change, and the line that says it.
    struct Case: Sendable, CustomTestStringConvertible {
        let words: String
        let change: @Sendable (inout LapsQuestion) -> Void
        var testDescription: String { words }

        init(_ words: String, _ change: @escaping @Sendable (inout LapsQuestion) -> Void) {
            (self.words, self.change) = (words, change)
        }

        /// Laps or runs as many as `was` and as `now`, each with a best of 1:30.
        static func laps(
            _ words: String, _ was: Int, _ now: Int, runs: (was: Bool, now: Bool) = (false, false),
            by timing: SessionTiming.Source?, same: LapsQuestion.Same? = nil
        ) -> Case {
            Case(words) {
                func some(_ count: Int, _ areRuns: Bool) -> LapsQuestion.Laps {
                    .init(TimedLaps(count: count, best: count == 0 ? nil : 90), areRuns: areRuns)
                }
                ($0.timing, $0.same) = (timing, same)
                $0.laps = .init(was: some(was, runs.was), now: some(now, runs.now))
            }
        }

        static func named(_ words: String, _ laps: LapsQuestion.NamedLap...) -> Case {
            Case(words) { $0.named = laps }
        }
    }

    static let ofTheLaps: [Case] = [
        .laps("It has 3 laps in place of 2, counted by the file.", 2, 3, by: .file),
        .laps("It has 3 laps in place of 2, timed by the circuit's line.", 2, 3, by: .circuit),
        .laps("It has 3 laps in place of 2, timed by the session's own line.", 2, 3, by: .own),
        .laps(
            "It has 1 run in place of 3 laps, timed between the session's start and finish.", 3, 1, runs: (false, true),
            by: nil),
        .laps("It has 3 laps in place of 3 runs, counted by the file.", 3, 3, runs: (true, false), by: .file),
        .laps(
            "It has 3 runs in place of 2, timed between the session's start and finish.", 2, 3, runs: (true, true),
            by: nil),
        .laps("It still has no whole laps, counted by the file.", 0, 0, by: .file),
        .laps(
            "It has 3 laps as before, counted by the file. What is driven before, between or after them is counted "
                + "otherwise.", 3, 3, by: .file, same: .besidesWholeOnes),
        Case("The start and finish set in this video go.") { $0.runLines = .gone },
        Case("The session's start and finish take the place of those set in this video.") { $0.runLines = .replaced },
    ]

    static let ofTheLapsItNames: [Case] = [
        .named("Lap 2 is lap 3.", .init(use: .coached, was: 2, now: 3), .init(use: .compared, was: 2, now: 3)),
        .named(
            "Lap 1 is lap 2 and lap 2 is lap 3.", .init(use: .coached, was: 2, now: 3),
            .init(use: .reference, was: 1, now: 2)),
        .named(
            "Lap 2 is not there any more, so Coaching goes by the lap at the playhead.",
            .init(use: .coached, was: 2, now: nil)),
        .named(
            "Lap 2 is not there any more, so Coaching reads against the best lap.",
            .init(use: .reference, was: 2, now: nil)),
        .named(
            "Lap 2 is not there any more, so there is no Compare Laps any more.",
            .init(use: .compared, was: 2, now: nil, hasBest: false)),
        .named(
            "Laps 3 and 5 are not there any more, so there is no Compare Laps any more.",
            .init(use: .compared, was: 5, now: nil, hasBest: false),
            .init(use: .compared, was: 3, now: nil, hasBest: false)),
        Case("The export is of lap 3 in place of lap 2.") { $0.exported = .init(was: 2...2, now: 3...3) },
        Case("The export was of laps 2 to 3, not there any more, and is of the whole video.") {
            $0.exported = .init(was: 2...3, now: nil)
        },
    ]

    static let ofTheCircuit: [Case] = [
        Case("Its circuit is Spa in place of Sonoma.") { $0.circuit = .init(was: "Sonoma", now: "Spa") },
        Case("Its circuit is Spa.") { $0.circuit = .init(was: nil, now: "Spa") },
        Case("The Logbook has it at no circuit the app knows, in place of Spa.") {
            $0.circuit = .init(was: "Spa", now: nil)
        },
        Case("The track's edges are the circuit's.") { $0.edges = .taken },
        Case("The circuit's track edges take the place of those this video has.") { $0.edges = .replaced },
        Case("Its turns have the circuit's names.") {
            $0.turns = .init(count: .init(was: 9, now: 9), namesTaken: 9)
        },
        Case("The circuit's names take the place of 2 this video has.") {
            $0.turns = .init(count: .init(was: 9, now: 9), namesGone: 2, namesTaken: 9)
        },
        Case("The map numbers no corners in place of 9.") {
            $0.turns = .init(count: .init(was: 9, now: 0), namesTaken: 9)
        },
        Case("The map numbers a corner at another place.") {
            $0.turns = .init(count: .init(was: 9, now: 9), elsewhere: 1)
        },
        Case("The map numbers 2 corners at another place.") {
            $0.turns = .init(count: .init(was: 9, now: 9), elsewhere: 2)
        },
        Case("The map gives its corners other numbers.") { $0.turns = .init(count: .init(was: 9, now: 9)) },
        Case("Each lap is divided into 3 parts on the straights in place of no gate.") {
            $0.sectors = .init(was: SectorSpec(mode: .manual), now: SectorSpec(mode: .cornerAware, count: 3))
        },
    ]

    static let ofOtherSessions: [Case] = [
        Case("Coaching reads it against its own best lap, as the Logbook gives none of S.") {
            ($0.referenceSession, $0.reference) = ("S", .init(was: .init(number: 2, seconds: 90), now: nil))
        },
        Case("Coaching reads it against lap 2 (1:30.00) of S.") {
            ($0.referenceSession, $0.reference) = ("S", .init(was: nil, now: .init(number: 2, seconds: 90)))
        },
        Case("Coaching reads it against lap 2 (1:30.00) of S as the Logbook times that.") {
            let lap = LapsQuestion.OtherLap(number: 2, seconds: 90)
            ($0.referenceSession, $0.reference) = ("S", .init(was: lap, now: lap))
        },
        Case("It has no personal best to draw any more.") {
            $0.personalBest = .init(was: .init(seconds: 90), now: nil)
        },
        Case("The personal best it draws is 1:29.00 in place of 1:30.00.") {
            $0.personalBest = .init(was: .init(seconds: 90), now: .init(seconds: 89))
        },
        Case("The personal best it draws is the lap of 1:30.00 as the Logbook times it.") {
            $0.personalBest = .init(was: .init(seconds: 90), now: .init(seconds: 90))
        },
    ]

    @Test(arguments: [ofTheLaps, ofTheLapsItNames, ofTheCircuit, ofOtherSessions].joined())
    func eachChangeHasItsLine(_ one: Case) {
        var question = LapsQuestion()
        one.change(&question)
        #expect(!question.isEmpty)
        #expect(lines(one.change) == [one.words])
    }

    @Test func aQuestionWithNothingInItIsNotAsked() {
        #expect(LapsQuestion().isEmpty)
        var question = LapsQuestion()
        question.timing = .circuit
        #expect(question.isEmpty)
        question.edges = .taken
        #expect(!question.isEmpty)
    }
}
