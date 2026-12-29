import Foundation
import Testing

@testable import ProjectModel

/// #935: a video that an earlier version saved is asked once, for each data file that it works on otherwise than its
/// session is worked on in the Logbook, whose processing it is to be.
@Suite("Whose processing a video of an earlier version is to have (#935)")
struct ProcessingQuestionTests {
    static let kph = CalculatedFieldSpec(name: "kph", expression: "speed * 3.6", unit: "km/h")
    static let half = CalculatedFieldSpec(name: "half", expression: "[aux:kph] / 2", unit: "km/h")
    static let red = DataProcessing(resampleHertz: 10, smoothingSeconds: 0.5, calculatedFields: [kph])

    let entry = LogbookEntry(
        file: .init(path: "/log.csv", contentHash: "a", byteCount: 1, importerID: "racerender-csv"), car: "Red")

    static func mappings(car: DataProcessing = red, all: [CalculatedFieldSpec] = []) -> LogbookMappings {
        LogbookMappings(
            allSessions: .init(), processing: DataProcessing(calculatedFields: all),
            cars: [Car(name: "Red", processing: car)])
    }

    /// As a version before schema 23 saved it, opened now.
    func video(_ changes: (inout DataInputSettings) -> Void...) throws -> Project {
        var project = Project()
        for change in changes {
            var settings = DataInputSettings()
            settings.logbookEntryID = entry.id
            change(&settings)
            project.inputs.append(
                Input(label: "log", source: MediaReference(path: "log.csv"), kind: .data(settings)))
        }
        project.schemaVersion = 22
        return try Project.decode(try project.encoded())
    }

    /// With every file its session's own, unless `files` says otherwise.
    func question(
        _ project: Project, _ mappings: LogbookMappings = mappings(), files: [InputID: UUID]? = nil,
        entry other: LogbookEntry? = nil
    ) -> ProcessingQuestion? {
        let all = Dictionary(uniqueKeysWithValues: project.dataInputs.map { ($0.id, entry.id) })
        return project.processingQuestion(files: files ?? all, in: mappings) { [entry] in
            $0 == entry.id ? other ?? entry : nil
        }
    }

    static func settings(_ project: Project, _ index: Int = 0) throws -> DataInputSettings {
        try #require(project.inputs[index].dataSettings)
    }

    // MARK: - Who is asked

    /// Set by the step to schema 23, whatever the file says, and by nothing else.
    @Test func onlyAVideoOfAnEarlierVersionIsAsked() throws {
        let old = try video { $0.smoothingSeconds = 1 }
        #expect(try Self.settings(old).isProcessingUnanswered && !Self.settings(old).followsLogbookProcessing)
        #expect(question(old)?.input == old.inputs[0].id)
        // Saved unanswered, it is asked when it is opened again.
        #expect(question(try Project.decode(try old.encoded())) != nil)

        // One made since, whose driver chose This Video's Own.
        var made = old
        made.inputs[0].changeDataSettings { $0.isProcessingUnanswered = false }
        made.useLogbookProcessing(made.inputs[0].id, copy: Self.red)
        made.useOwnProcessing(made.inputs[0].id)
        made.inputs[0].changeDataSettings { $0.smoothingSeconds = 1 }
        #expect(question(try Project.decode(try made.encoded())) == nil)
        #expect(!DataInputSettings().isProcessingUnanswered)
    }

    /// The builds between the step to schema 23 and the question wrote no answer. Whether such a file is its driver's
    /// choice cannot be told, so it is not asked.
    @Test func aVideoOfSchema23WithoutTheFieldIsNotAsked() throws {
        let old = try video { $0.smoothingSeconds = 1 }
        let text = try #require(String(bytes: try old.encoded(), encoding: .utf8))
        try #require(text.contains("\"isProcessingUnanswered\" : true,"))
        let without = text.replacing("\"isProcessingUnanswered\" : true,", with: "")
        let project = try Project.decode(Data(without.utf8))
        #expect(project.schemaVersion == Project.currentSchemaVersion)
        #expect(question(project) == nil && !project.hasUnansweredProcessing)
        #expect(try Self.settings(project).smoothingSeconds == 1)
    }

    /// One that follows has nothing to be asked, whoever had it follow.
    @Test func oneThatFollowsIsNotAsked() throws {
        var project = try video { $0.smoothingSeconds = 1 }
        project.useLogbookProcessing(project.inputs[0].id, copy: DataProcessing())
        #expect(question(project) == nil && !project.hasUnansweredProcessing)
    }

    /// Another file than the session's by its bytes, one of no session, and one of a session this Logbook lacks.
    @Test func onlyTheSessionsOwnFileIsAskedAbout() throws {
        let project = try video { $0.smoothingSeconds = 1 }
        let id = project.inputs[0].id
        #expect(question(project, files: [:]) == nil)
        #expect(question(project, files: [id: UUID()]) == nil)
        #expect(question(project, files: [id: entry.id]) != nil)
        // It goes on being due, for when the session is there.
        #expect(project.hasUnansweredProcessing)
    }

    /// One after the other, each about its own file.
    @Test func severalFilesAreAskedAboutInTurn() throws {
        var project = try video(
            { $0.smoothingSeconds = 1 }, { $0.takeProcessing(Self.red) }, { $0.resampleHertz = 25 })
        #expect(question(project)?.input == project.inputs[0].id)
        project.answerProcessingQuestion(project.inputs[0].id)
        let last = try #require(question(project))
        #expect(last.input == project.inputs[2].id)
        #expect(last.parts == [.setting(.resampling), .setting(.smoothing), .fields])
        project.answerProcessingQuestion(last.input)
        #expect(question(project) == nil)
        // The second is as its session is. It is asked when the session no longer is.
        #expect(question(project, Self.mappings(car: DataProcessing()))?.input == project.inputs[1].id)
    }

    // MARK: - What differs

    @Test func itNamesWhatDiffers() throws {
        let plain = try #require(question(try video { _ in }))
        #expect(plain.parts == [.setting(.resampling), .setting(.smoothing), .fields] && !plain.movesPositions)
        let speed = DataProcessing(deriveSpeedFromPosition: false)
        #expect(question(try video { _ in }, Self.mappings(car: speed))?.parts == [.setting(.speed)])
        #expect(question(try video { _ in }, Self.mappings(car: DataProcessing())) == nil)
    }

    /// The same settings leave nothing to choose between, though the video smooths its positions with them.
    @Test func theSameSettingsAskNothing() throws {
        let project = try video { $0.takeProcessing(Self.red) }
        #expect(try Self.settings(project).worksOnSamples && Self.settings(project).leavesPositionsAsRecorded == false)
        #expect(question(project) == nil && project.hasUnansweredProcessing)
        // What a slider of steps of a tenth leaves is what the menu says.
        let slid = try video { $0.smoothingSeconds = 0.1 + 0.2 }
        #expect(question(slid, Self.mappings(car: DataProcessing(smoothingSeconds: 0.3))) == nil)
    }

    /// Fields listed in another order are the same, unless one is then worked out before one it reads.
    @Test func theOrderOfTheFieldsAloneIsNoDifference() throws {
        let other = CalculatedFieldSpec(name: "revs", expression: "rpm / 1000")
        let car = Self.mappings(car: DataProcessing(calculatedFields: [Self.kph, Self.half, other]))
        #expect(question(try video { $0.calculatedFields = [other, Self.kph, Self.half] }, car) == nil)
        #expect(question(try video { $0.calculatedFields = [other, Self.half, Self.kph] }, car)?.parts == [.fields])
    }

    // MARK: - The answers

    /// Off is said as off, so nothing of the car's shows through, and a field of the car's by the same name is
    /// replaced. What the session had of its own goes.
    @Test func savingGivesTheSessionAllTheVideoHas() throws {
        var logged = entry
        logged.ownProcessing = DataProcessing(
            smoothingSeconds: 2, calculatedFields: [CalculatedFieldSpec(name: "old", expression: "rpm")])
        let own = CalculatedFieldSpec(name: "kph", expression: "speed * 3.7", unit: "km/h")
        let project = try video {
            $0.deriveHeadingFromPosition = false
            $0.calculatedFields = [Self.half, own]
        }
        let mappings = Self.mappings(
            car: DataProcessing(
                deriveSpeedFromPosition: false, resampleHertz: 10, smoothingSeconds: 0.5, calculatedFields: [Self.kph]))
        let asked = try #require(question(project, mappings, entry: logged))
        #expect(asked.replacesOwn && asked.arriving.isEmpty)

        let edit = LogbookMappingEdit(saving: try Self.settings(project), to: logged)
        #expect(edit.place == .session(entry.id) && edit.rows.isEmpty)
        logged.ownProcessing = edit.edited(logged.ownProcessing)
        #expect(logged.ownProcessing == edit.processing?.new)
        #expect(
            logged.ownProcessing
                == DataProcessing(
                    deriveSpeedFromPosition: true, deriveHeadingFromPosition: false, resampleHertz: 0,
                    smoothingSeconds: 0, calculatedFields: [own, Self.half]))
        var following = project
        following.useLogbookProcessing(project.inputs[0].id, copy: mappings.processing(for: logged))
        // One reads the other, and is worked out after it now.
        #expect(try Self.settings(following).processing == Self.settings(project).processing.asOneLevel)
    }

    /// A field of another name that the car or all sessions have cannot be kept out by a session.
    @Test func aFieldFromAboveStillArrivesAndIsNamed() throws {
        let all = CalculatedFieldSpec(name: "half", expression: "speed / 2")
        let mappings = Self.mappings(all: [all])
        let project = try video { $0.smoothingSeconds = 1 }
        let asked = try #require(question(project, mappings))
        #expect(Set(asked.arriving) == ["kph", "half"])
        var logged = entry
        logged.ownProcessing = LogbookMappingEdit(saving: try Self.settings(project), to: logged).edited(.init())
        #expect(Set(mappings.processing(for: logged).calculatedFields.map(\.name)) == ["kph", "half"])
        let words = ProcessingWording.saved(asked, file: "log", session: "Test")
        #expect(words.contains("as well, which its car or all sessions have") && words.contains("“kph”"))
        #expect(words.contains("before you quit"))
    }

    /// Undo of the answer gives the video its own back and does not ask again; nor does Undo of a step taken before
    /// the answer. A file that was away when nothing was answered is still asked about when Undo brings it back.
    @Test func anAnswerOutlastsUndo() throws {
        let before = try video({ $0.smoothingSeconds = 1 }, { $0.resampleHertz = 25 })
        let id = before.inputs[0].id
        var answered = before
        answered.answerProcessingQuestion(id)
        answered.useLogbookProcessing(id, copy: Self.red)
        let undone = before.keepingRecords(of: answered)
        #expect(try Self.settings(undone).smoothingSeconds == 1 && !Self.settings(undone).followsLogbookProcessing)
        #expect(question(undone)?.input == before.inputs[1].id)
        #expect(question(try Project.decode(try undone.encoded()))?.input == before.inputs[1].id)
        var removed = answered
        removed.inputs.removeAll()
        #expect(question(before.keepingRecords(of: removed))?.input == id)
        #expect(before.keepingRecords(of: before) == before)
    }

    /// The bar's record is not a change of anything drawn or read.
    @Test func answeringChangesNothingElse() throws {
        let before = try video { $0.smoothingSeconds = 1 }
        var closed = before
        closed.answerProcessingQuestion(before.inputs[0].id)
        #expect(closed != before)
        closed.inputs[0].changeDataSettings { $0.isProcessingUnanswered = true }
        #expect(closed == before)
    }

    // MARK: - The words

    @Test func theWordsNameWhatDiffersAndWhatAnAnswerDoes() throws {
        let positions = "leave the positions as recorded, so the map’s line and the lap times can change"
        let smoothed = ProcessingWording.words(
            try #require(question(try video { $0.smoothingSeconds = 1 }, Self.mappings(car: DataProcessing()))))
        #expect(smoothed.hasPrefix("Smoothing is set another way there.") && smoothed.contains(positions))
        #expect(
            !smoothed.contains("in place of its own") && smoothed.contains("Close this to keep the video as it is."))
        var logged = entry
        logged.ownProcessing = DataProcessing(smoothingSeconds: 0)
        let plain = ProcessingWording.words(try #require(question(try video { _ in }, entry: logged)))
        #expect(plain.hasPrefix("Resampling and Calculated Fields are set another way there."))
        #expect(!plain.contains(positions) && plain.contains("to the session in place of its own: the video"))
        let fields = ProcessingWording.words(
            try #require(question(try video { $0.calculatedFields = [Self.kph] }, Self.mappings(car: .init()))))
        #expect(fields.hasPrefix("Calculated Fields are set") && !fields.contains("either way"))

        var before = DataInputSettings()
        #expect(!ProcessingWording.follows("log", session: "Test", before: before).contains("positions"))
        before.resampleHertz = 5
        #expect(ProcessingWording.follows("log", session: "Test", before: before).contains("as recorded again"))
    }
}
