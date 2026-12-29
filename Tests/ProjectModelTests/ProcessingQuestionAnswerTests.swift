import Foundation
import Testing

@testable import ProjectModel

/// What answers the question besides its own buttons, who is one question, and what is said before an answer is given
/// (#935).
extension ProcessingQuestionTests {
    // MARK: - Settings changed in the video

    /// Nothing is due while the two are the same. What the driver then sets is not asked about, nor is it when the
    /// session is given something else later.
    @Test func settingTheVideosOwnBeforeAnythingIsDueAnswers() throws {
        var project = try video { $0.takeProcessing(Self.red) }
        let id = project.inputs[0].id
        try #require(question(project) == nil && project.hasUnansweredProcessing)
        // A control that writes what is there already chooses nothing.
        project.changeOwnProcessing(id) { $0.resampleHertz = 10 }
        #expect(project.hasUnansweredProcessing)

        let before = project
        project.changeOwnProcessing(id) { $0.resampleHertz = 25 }
        #expect(try Self.settings(project).resampleHertz == 25 && !project.hasUnansweredProcessing)
        #expect(question(project) == nil && question(project, Self.mappings(car: .init())) == nil)
        let undone = before.keepingRecords(of: project)
        #expect(try Self.settings(undone).resampleHertz == 10 && !undone.hasUnansweredProcessing)
    }

    /// With the question up, a change of any of them is the answer, a calculated field as well.
    @Test func settingTheVideosOwnWithTheQuestionUpAnswersIt() throws {
        let asked = try video { $0.smoothingSeconds = 1 }
        let id = asked.inputs[0].id
        let changes: [(inout DataInputSettings) -> Void] = [
            { $0.smoothingSeconds = 2 }, { $0.resampleHertz = 25 }, { $0.deriveSpeedFromPosition.toggle() },
            { $0.deriveHeadingFromPosition.toggle() }, { $0.calculatedFields.append(Self.kph) },
        ]
        for change in changes {
            var project = asked
            try #require(question(project) != nil)
            project.changeOwnProcessing(id, change)
            #expect(project.inputs != asked.inputs && question(project) == nil)
        }
        // One that follows is not the video's to change.
        var following = asked
        following.useLogbookProcessing(id, copy: Self.red)
        let same = following
        following.changeOwnProcessing(id) { $0.smoothingSeconds = 2 }
        #expect(following == same)
    }

    /// As In the Logbook chosen in the inspector takes the question away, and choosing this video's own after that does
    /// not bring it back.
    @Test func followingFromTheInspectorAnswersIt() throws {
        var project = try video { $0.smoothingSeconds = 1 }
        let id = project.inputs[0].id
        try #require(question(project) != nil)
        project.answerProcessingQuestion(id)
        project.useLogbookProcessing(id, copy: Self.red)
        #expect(question(project) == nil)
        project.useOwnProcessing(id)
        project.changeOwnProcessing(id) { $0.smoothingSeconds = 3 }
        #expect(question(project) == nil)
    }

    // MARK: - A file split in two

    /// As Split at Playhead leaves it: the second half has all the first has, under an id and a name of its own.
    private func split(_ project: Project) -> Project {
        var project = project
        var second = project.inputs[0]
        (second.id, second.label) = (InputID(), "log 2")
        project.inputs.insert(second, at: 1)
        return project
    }

    /// The halves are one file of one session: one question, which says so, and one answer.
    @Test func theHalvesOfASplitFileAreOneQuestion() throws {
        let whole = try video({ $0.smoothingSeconds = 1 }, { $0.resampleHertz = 25 })
        let project = split(whole)
        let halves = project.inputs.prefix(2).map(\.id)
        let asked = try #require(question(project))
        #expect(asked.inputs == halves && asked.input == halves[0])
        #expect(ProcessingWording.questionTitle("log", parts: 2).hasPrefix("“log” (in 2 parts) is not worked on"))
        #expect(ProcessingWording.questionTitle("log").hasPrefix("“log” is not worked on"))
        #expect(ProcessingWording.saved(asked, file: "log", session: "Test").contains("“log” (in 2 parts) follows"))

        // Whichever half is answered for. The other data file is still asked about.
        for id in halves {
            var closed = project
            closed.answerProcessingQuestion(id)
            #expect(question(closed)?.inputs == [project.inputs[2].id])
            #expect(question(try Project.decode(try closed.encoded()))?.inputs == [project.inputs[2].id])
            // Undo of the split, and Redo, leave both answered for.
            #expect(question(whole.keepingRecords(of: closed))?.inputs == [project.inputs[2].id])
            #expect(question(project.keepingRecords(of: closed))?.inputs == [project.inputs[2].id])
        }
        // Answered before Redo brings the second half back.
        var one = whole
        one.answerProcessingQuestion(halves[0])
        #expect(question(project.keepingRecords(of: one))?.inputs == [project.inputs[2].id])
        // Changing one half is an answer for both.
        var changed = project
        changed.changeOwnProcessing(halves[1]) { $0.smoothingSeconds = 2 }
        #expect(question(changed)?.inputs == [project.inputs[2].id])
        #expect(try Self.settings(changed).smoothingSeconds == 1 && Self.settings(changed, 1).smoothingSeconds == 2)
    }

    /// Halves given settings of their own each by the earlier version are two questions: one answer cannot keep both.
    /// So are two files of one name in two sessions, and two files.
    @Test func whatIsNotOneFileWorkedOnInOneWayIsNotOneQuestion() throws {
        let project = split(try video { $0.smoothingSeconds = 1 })
        let ids = project.inputs.map(\.id)
        #expect(project.unansweredParts(with: ids[1]) == ids)
        var other = project
        other.inputs[1].changeDataSettings { $0.resampleHertz = 25 }
        #expect(question(other)?.inputs == [ids[0]])
        other = project
        other.inputs[1].changeDataSettings { $0.logbookEntryID = UUID() }
        #expect(question(other)?.inputs == [ids[0]])
        other = project
        other.inputs[1].source = MediaReference(path: "other.csv")
        #expect(question(other)?.inputs == [ids[0]])
        other = project
        other.useLogbookProcessing(ids[0], copy: Self.red)
        #expect(question(other)?.inputs == [ids[1]])
    }

    // MARK: - What saving cannot do

    /// A field that only the car or all sessions have comes with either answer. When it is all the difference, saving
    /// would give the video just what following does, and cut the session off from its car for nothing.
    @Test func savingIsNotOfferedWhenTheVideoWouldReadTheSame() throws {
        let car = Self.mappings(car: .init(calculatedFields: [Self.kph]))
        let only = try #require(question(try video { _ in }, car))
        #expect(!only.canSave && only.arriving == ["kph"])
        let words = ProcessingWording.words(only)
        #expect(words.hasPrefix("Its car or all sessions have “kph” there, which a session cannot leave out."))
        #expect(!words.contains("save this") && words.hasSuffix("Close this to keep the video as it is."))

        // Something else differs too: saving keeps that, and the bar says what comes all the same.
        let more = try #require(question(try video { $0.smoothingSeconds = 1 }, car))
        #expect(more.canSave)
        #expect(ProcessingWording.words(more).contains("“kph” comes either way, from its car or all sessions."))
        // The session's own smoothing is what differs, and saving would take that away.
        var logged = entry
        logged.ownProcessing = DataProcessing(smoothingSeconds: 2)
        #expect(try #require(question(try video { _ in }, car, entry: logged)).canSave)
        // Many are counted.
        let many = (1...5).map { CalculatedFieldSpec(name: "f\($0)", expression: "rpm") }
        let asked = try #require(question(try video { _ in }, Self.mappings(car: .init(calculatedFields: many))))
        #expect(ProcessingWording.words(asked).contains("have “f1”, “f2”, and 3 more there"))
    }

    /// Two fields that read each other have no order in which each finds the other: which is first decides.
    @Test func fieldsThatReadEachOtherInARingDifferByTheirOrder() throws {
        let a = CalculatedFieldSpec(name: "a", expression: "[aux:b] + 1")
        let b = CalculatedFieldSpec(name: "b", expression: "[aux:a] + 1")
        #expect(![a, b].isEachAfterItsReads && ![b, a].isEachAfterItsReads)
        #expect([Self.kph, Self.half].isEachAfterItsReads && ![Self.half, Self.kph].isEachAfterItsReads)
        let (one, other) = (DataProcessing(calculatedFields: [a, b]), DataProcessing(calculatedFields: [b, a]))
        #expect(one.partsReadOtherwise(than: other) == [.fields] && one.partsReadOtherwise(than: one).isEmpty)
    }

    /// The Logbook did not take the settings: the session has what it had, or something else, and there is nothing for
    /// the video to follow, so it is asked still.
    @Test func aSessionThatDidNotTakeTheSettingsGivesNothingToFollow() throws {
        let project = try video { $0.smoothingSeconds = 1 }
        let edit = LogbookMappingEdit(saving: try Self.settings(project), to: entry)
        #expect(Self.mappings().processing(for: entry, ifItTook: edit) == nil)
        var taken = entry
        taken.ownProcessing = DataProcessing(smoothingSeconds: 2)
        #expect(Self.mappings().processing(for: taken, ifItTook: edit) == nil)
        taken.ownProcessing = edit.edited(entry.ownProcessing)
        #expect(Self.mappings().processing(for: taken, ifItTook: edit)?.smoothingSeconds == 1)
        #expect(question(project) != nil)
        #expect(ProcessingWording.notSaved.contains("keeps it and does not follow"))
    }
}
