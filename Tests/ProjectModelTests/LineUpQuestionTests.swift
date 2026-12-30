import Foundation
import Testing

@testable import ProjectModel

/// A video that an earlier version saved is asked once, of the file of a session's other logger that does not lie beside
/// the first as the Logbook has the two, whose line-up it is to be (#936).
@Suite("Whose line-up a video of an earlier version is to have (#936)")
struct LineUpQuestionTests {
    typealias Seating = SeatingTests
    static let byRPM = LoggerLineUp(offset: 17.5, origin: .match(role: "rpm", score: 0.99))

    /// The session's own file and its other logger's, as a version before schema 24 saved them, opened now. The loggers
    /// lie so that their second 0 is the session's second `offsets`; `nil` for one that is where adding it left it.
    static func video(_ offsets: Double?..., own: SyncSettings = SyncSettings(startPositionInInput: 30)) throws
        -> Project
    {
        var project = Project(inputs: [Seating.data("log", own)])
        for offset in offsets {
            let sync = offset.map {
                SyncSettings(
                    startPositionInInput: own.startPositionInInput - $0, offsetInProject: own.offsetInProject,
                    playSpeed: own.playSpeed)
            }
            project.inputs.append(Seating.data("ecu", entry: nil, joined: Seating.session, sync ?? .identity))
        }
        project.schemaVersion = 23
        return try Project.decode(project.encoded())
    }

    static func question(
        _ project: Project, _ lineUp: LoggerLineUp? = byRPM, files: [InputID: UUID]? = nil,
        spans: [InputID: ClosedRange<Double>] = [:]
    ) -> LineUpQuestion? {
        let all = Dictionary(uniqueKeysWithValues: project.dataInputs.map { ($0.id, Seating.session) })
        return project.lineUpQuestion(
            files: files ?? all,
            record: { _ in
                .init(path: "/ecu.csv", contentHash: "b", byteCount: 1, importerID: "racerender-csv", lineUp: lineUp)
            }, span: { spans[$0] })
    }

    static func isUnanswered(_ project: Project) -> [Bool] {
        project.dataInputs.map { $0.dataSettings?.isLineUpUnanswered ?? false }
    }

    // MARK: - Who is asked

    @Test func onlyAVideoOfAnEarlierVersionIsAsked() throws {
        let old = try Self.video(15)
        // The session's own file is no other logger's.
        #expect(Self.isUnanswered(old) == [false, true])
        let question = try #require(Self.question(old))
        #expect(question.inputs == [old.inputs[1].id] && question.first == old.inputs[0].id)
        #expect(question.session == Seating.session && question.logbooks == Self.byRPM)
        #expect(abs(try #require(question.own).offset - 15) < 1e-9 && question.own?.origin == .byHand)
        #expect(abs(try #require(question.seconds) - 2.5) < 1e-9)
        #expect(Self.question(try Project.decode(old.encoded())) == question, "saved unanswered, it is asked again")

        // One made since, whose driver chose This Video's Own, and one a build of schema 24 saved before the question.
        var made = old
        made.inputs[1].changeDataSettings { $0.isLineUpUnanswered = false }
        #expect(Self.question(made) == nil && !made.hasUnansweredLineUp)
        let text = try #require(String(bytes: old.encoded(), encoding: .utf8))
        let silent = text.replacing("\"isLineUpUnanswered\" : true", with: "\"notKnown\" : true")
        try #require(silent != text)
        #expect(Self.question(try Project.decode(Data(silent.utf8))) == nil)
    }

    @Test func aSecondDataFileOfNoSessionIsNotAskedAbout() throws {
        var project = Project(inputs: [Seating.data("log", .identity), Seating.data("other", entry: nil, .identity)])
        project.inputs[1].sync.startPositionInInput = 4
        project.schemaVersion = 23
        let old = try Project.decode(project.encoded())
        #expect(Self.isUnanswered(old) == [false, false] && Self.question(old) == nil)
        #expect(old.inputs[1].sync == project.inputs[1].sync)
    }

    @Test func oneThatIsNotTheLogbooksFileIsNotAskedAbout() throws {
        let old = try Self.video(15)
        #expect(Self.question(old, files: [:]) == nil)
        #expect(Self.question(old, files: [old.inputs[0].id: Seating.session]) == nil)
        // Nor without the session's own file, beside which it would lie.
        var alone = old
        alone.inputs.remove(at: 0)
        #expect(Self.question(alone) == nil)
    }

    /// In the same place there is nothing to choose, and it is asked once the Logbook has another.
    @Test func theSamePlaceAsksNothing() throws {
        let old = try Self.video(17.5)
        #expect(Self.question(old) == nil && old.hasUnansweredLineUp)
        #expect(Self.question(try Self.video(17.504)) == nil, "a difference that reads 0.00 s")
        #expect(Self.question(old, LoggerLineUp(offset: 18, origin: .byHand)) != nil)
    }

    /// Lined up in the video and not in the Logbook, only the session can take it. Where adding it left it, nobody lined
    /// it up, and there is nothing to take either.
    @Test func whatTheLogbookHasNotLinedUpIsAskedAboutWhereTheVideoHas() throws {
        let question = try #require(Self.question(try Self.video(15), nil))
        #expect(question.logbooks == nil && question.seconds == nil && question.own != nil)
        #expect(Self.question(try Self.video(nil), nil) == nil)
        #expect(Self.question(try Self.video(nil)) != nil, "the Logbook has it, and that is a choice")
    }

    /// Two recordings that play at different speeds are lined up at one moment only, and one that lies outside the
    /// session would give it nothing.
    @Test func whatIsNoLineUpIsNotOfferedToTheSession() throws {
        var old = try Self.video(15)
        old.inputs[1].sync.playSpeed = 0.5
        let question = try #require(Self.question(old))
        #expect(question.own == nil && question.seconds == nil && question.logbooks != nil)
        #expect(Self.question(old, nil) == nil)

        let far = try Self.video(500)
        let spans = [far.inputs[0].id: 0.0...90, far.inputs[1].id: 0.0...120]
        #expect(Self.question(far, spans: spans)?.own == nil && Self.question(far, spans: spans)?.logbooks != nil)
        #expect(Self.question(far, nil, spans: spans) == nil)
        let near = try Self.video(15)
        #expect(Self.question(near, spans: [near.inputs[0].id: 0...90, near.inputs[1].id: 0...120])?.own != nil)
    }

    // MARK: - Answers

    /// The halves of a split file lie in one place and are one question; one put elsewhere is another.
    @Test func theHalvesOfASplitFileAreOneQuestion() throws {
        var old = try Self.video(15, 15, 9)
        // As a split leaves the second half: later on the timeline, and as much further into the file.
        old.inputs[2].sync.offsetInProject += 8
        old.inputs[2].sync.startPositionInInput += 8
        let question = try #require(Self.question(old))
        #expect(question.inputs == [old.inputs[1].id, old.inputs[2].id])
        old.answerLineUpQuestion(old.inputs[2].id)
        #expect(Self.isUnanswered(old) == [false, false, false, true])
        #expect(Self.question(old)?.inputs == [old.inputs[3].id])
    }

    /// Taking the Logbook's moves the file by what the question says; saving the video's moves nothing.
    @Test func eitherAnswerLeavesItFollowing() throws {
        let old = try Self.video(15)
        let (id, question) = (old.inputs[1].id, try #require(Self.question(old)))
        var taken = old
        taken.answerLineUpQuestion(id)
        taken.useLogbookLineUp(id, copy: question.logbooks)
        #expect(taken.takesLineUpFromLogbook(id) && Self.question(taken) == nil)
        try VideoLoggerFollowingTests.expectInStep(taken)

        var saved = old
        saved.answerLineUpQuestion(id)
        saved.useLogbookLineUp(id, copy: question.own)
        #expect(saved.takesLineUpFromLogbook(id) && saved.inputs.map(\.sync) == old.inputs.map(\.sync))
    }

    /// Undo of what an answer did leaves the answer, for both halves.
    @Test func anAnswerOutlastsUndo() throws {
        let old = try Self.video(15, 15)
        var now = old
        now.answerLineUpQuestion(old.inputs[1].id)
        #expect(Self.isUnanswered(old.keepingRecords(of: now)) == [false, false, false])
        #expect(Self.isUnanswered(old.keepingRecords(of: old)) == [false, true, true])
    }

    /// Answering alone changes nothing that is drawn.
    @Test func answeringChangesNothingElse() throws {
        let old = try Self.video(15)
        var answered = old
        answered.answerLineUpQuestion(old.inputs[1].id)
        #expect(answered != old)
        answered.inputs[1].changeDataSettings { $0.isLineUpUnanswered = true }
        #expect(answered == old)
    }

    /// Putting it elsewhere beside the first is to choose the video's own. Moving the first is not.
    @Test func placingItInTheVideoAnswers() throws {
        let old = try Self.video(15)
        let (own, id) = (old.inputs[0].id, old.inputs[1].id)
        #expect(old.answersLineUp(id) { $0.inputs[1].sync.startPositionInInput += 1 })
        #expect(old.answersLineUp(id) { $0.inputs[1].sync.playSpeed = 2 })
        #expect(!old.answersLineUp(id) { $0.inputs[1].label = "engine" })
        #expect(!old.answersLineUp(own) { $0.inputs[0].sync.startPositionInInput += 1 })
        #expect(
            !old.answersLineUp(id) { project in
                for index in project.inputs.indices { project.inputs[index].sync.offsetInProject += 3 }
            }, "the two moved together")
        var answered = old
        answered.answerLineUpQuestion(id)
        #expect(!answered.answersLineUp(id) { $0.inputs[1].sync.startPositionInInput += 1 })
    }

    // MARK: - The words

    @Test func theWordsSayWhereItIsAndWhatAnAnswerDoes() throws {
        typealias Words = LoggerFollowingWording
        let both = try #require(Self.question(try Self.video(15)))
        #expect(Words.questionTitle(both, file: "ecu") == "“ecu” is not lined up as its session is in the Logbook")
        #expect(
            Words.words(both, first: "log")
                == "It is lined up with “log” by RPM (match 0.99) there and is 2.50 s later than here. Use the "
                + "Logbook’s, or save this video’s to the session in its place: the video then follows the "
                + "session. Close this to keep the video as it is.")
        #expect(Words.words(try #require(Self.question(try Self.video(20))), first: "log").contains("2.50 s earlier"))

        var slow = try Self.video(15)
        slow.inputs[1].sync.playSpeed = 0.5
        let taking = Words.words(try #require(Self.question(slow)), first: "log")
        #expect(taking.contains("plays at the same speed. Use the Logbook’s, and") && !taking.contains("save"))

        let saving = try #require(Self.question(try Self.video(15, 15), nil))
        #expect(
            Words.questionTitle(saving, file: "ecu")
                == "“ecu” (in 2 parts) is lined up in this video and not in the Logbook")
        #expect(!Words.words(saving, first: "log").contains("Use the Logbook’s"))
        #expect(Words.saved(saving, file: "ecu", session: "Test").contains("“ecu” (in 2 parts) follows it"))
    }
}
