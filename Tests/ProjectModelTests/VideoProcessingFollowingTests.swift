import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #935: a data file of a video is worked on as its session is in the Logbook, by a copy the video keeps, or as the
/// video says.
@Suite("A video is worked on as its session is, or in its own way (#935)")
struct VideoProcessingFollowingTests {
    static let session = VideoMappingTests.session
    static let fields = [CalculatedFieldSpec(name: "kph", expression: "speed * 3.6", unit: "km/h")]
    static let car = DataProcessing(resampleHertz: 10, smoothingSeconds: 0.5, calculatedFields: fields)
    static let usual = DataInputSettings().processing

    static func input(following processing: DataProcessing? = nil) -> Input {
        var settings = DataInputSettings()
        settings.logbookEntryID = session
        if let processing { settings.followProcessing(processing) }
        return Input(label: "log", source: MediaReference(path: "log.csv"), kind: .data(settings))
    }

    static func settings(_ project: Project) throws -> DataInputSettings {
        try #require(project.inputs[0].dataSettings)
    }

    // MARK: - The copy

    /// Off and as recorded are said, not left out: what the video had before is not to come through.
    @Test func theCopyIsAllThatIsInForce() throws {
        var project = Project(inputs: [Self.input(following: Self.car)])
        #expect(try Self.settings(project).processing.smoothingSeconds == 0.5)
        #expect(try Self.settings(project).calculatedFields == Self.fields)
        let changes = project.followProcessing { _ in DataProcessing(resampleHertz: 0, smoothingSeconds: 0) }
        #expect(changes.map(\.input) == [project.inputs[0].id])
        #expect(changes.first?.parts == [.setting(.resampling), .setting(.smoothing), .fields])
        #expect(try Self.settings(project).processing == Self.usual)
        #expect(try Self.settings(project).resampleHertz == nil)
        // Taken: there is nothing more to take, so the document stays clean.
        #expect(project.followProcessing { _ in DataProcessing() }.isEmpty)
        #expect(ProcessingWording.followed(changes).contains("Resampling, Smoothing, and Calculated Fields"))
        #expect(changes.marksEdited(added: []) && !changes.marksEdited(added: [project.inputs[0].id]))
    }

    /// The fields of all three levels, each after those it reads whichever level they are of, and one of a name: the
    /// nearer level's.
    @Test func theFieldsOfAllThreeLevelsAreInTheCopy() throws {
        func field(_ name: String, _ expression: String) -> CalculatedFieldSpec {
            CalculatedFieldSpec(name: name, expression: expression)
        }
        let mappings = LogbookMappings(
            allSessions: .init(),
            processing: DataProcessing(calculatedFields: [field("share", "[aux:kph] / [aux:top]"), field("top", "1")]),
            cars: [
                Car(
                    name: "Red",
                    processing: DataProcessing(calculatedFields: [field("kph", "speed"), field("top", "[aux:kph] + 2")])
                )
            ])
        let own = DataProcessing(calculatedFields: [field("kph", "speed * 3.6"), field("late", "[aux:share] * 2")])
        let entry = DataProcessingTests.entry("a", car: "Red", own)
        var project = Project(inputs: [Self.input(following: DataProcessing())])
        #expect(project.followProcessing { _ in mappings.processing(for: entry) }.first?.parts == [.fields])
        let copy = try Self.settings(project).calculatedFields
        #expect(copy.map(\.name) == ["kph", "top", "share", "late"])
        #expect(
            copy.map(\.expression) == ["speed * 3.6", "[aux:kph] + 2", "[aux:kph] / [aux:top]", "[aux:share] * 2"])
    }

    /// Deleted from the Logbook, or on a Mac without it: the video keeps what it last had.
    @Test func withoutItsSessionItKeepsTheCopy() throws {
        var project = try Project.decode(try Project(inputs: [Self.input(following: Self.car)]).encoded())
        let before = project
        #expect(project.followProcessing { _ in nil }.isEmpty && project == before)
        let settings = try Self.settings(project)
        #expect(settings.followsLogbookProcessing && settings.smoothingSeconds == 0.5 && settings.resampleHertz == 10)
        #expect(ProcessingSource(settings, isInLogbook: false) == .kept)
        #expect(ProcessingWording.explanation(.kept, settings).contains("not in this Logbook"))
    }

    @Test func aFileWithItsOwnTakesNothing() throws {
        var project = Project(inputs: [Self.input()])
        let before = project
        #expect(project.followProcessing { _ in Self.car }.isEmpty && project == before)
    }

    // MARK: - Changing over

    /// To its own and it begins with what it had, the positions with the rest; back and the video's own are gone,
    /// which the project before the step has again.
    @Test func itsOwnBeginWithWhatWasInForce() throws {
        let following = Project(inputs: [Self.input(following: Self.car)])
        var project = following
        let id = project.inputs[0].id
        #expect(try Self.settings(project).leavesPositionsAsRecorded)
        project.useOwnProcessing(id)
        #expect(try Self.settings(project).processing == Self.settings(following).processing)
        #expect(try !Self.settings(project).leavesPositionsAsRecorded)
        #expect(project.followProcessing { _ in DataProcessing() }.isEmpty)
        project.inputs[0].changeDataSettings { $0.smoothingSeconds = 2 }
        project.useLogbookProcessing(id, copy: Self.car)
        #expect(project == following)
    }

    /// What the change does to the map and the lap times is said on both sides, once there is any.
    @Test func whatThePositionsDoIsSaid() throws {
        var settings = DataInputSettings()
        for source in [ProcessingSource.logbook, .kept, .own] {
            #expect(!ProcessingWording.explanation(source, settings).contains("positions"))
        }
        settings.smoothingSeconds = 0.5
        #expect(ProcessingWording.explanation(.logbook, settings).contains("leave the positions as recorded"))
        #expect(ProcessingWording.explanation(.own, settings).contains("reach the positions too"))
        #expect(ProcessingWording.isOwn("log", settings).contains("lap times can differ"))
    }

    @Test func thePopUpOffersWhatThereIs() {
        #expect(ProcessingSource.own.choices(canFollow: false).isEmpty, "no session: the inspector is as it was")
        #expect(ProcessingSource.own.choices(canFollow: true) == [.logbook, .own])
        #expect(ProcessingSource.logbook.choices(canFollow: true) == [.logbook, .own])
        #expect(ProcessingSource.kept.choices(canFollow: false) == [.kept, .own])
        #expect(ProcessingSource.kept.choices(canFollow: true) == [.logbook, .kept, .own])
    }

    // MARK: - A file entered in the Logbook after it was added

    @Test func aFileEnteredFollowsUnlessTheDriverHasSetIt() throws {
        let link = DataEnrolments.Link(entryID: Self.session, processing: Self.car)
        for own in [false, true] {
            var input = Self.input()
            input.changeDataSettings {
                $0.logbookEntryID = nil
                if own { $0.smoothingSeconds = 2 }
            }
            var project = Project(inputs: [input])
            let kept = project
            project.link(input.id, to: link)
            let settings = try Self.settings(project)
            #expect(settings.followsLogbookProcessing == !own && settings.smoothingSeconds == (own ? 2 : 0.5))
            #expect(settings.logbookEntryID == Self.session)
            // An Undo of something from before it was entered leaves it following.
            var enrolments = DataEnrolments()
            enrolments.record(link, of: input.id, in: project, at: 5)
            #expect(enrolments.restoring(kept, from: 4) == project)
        }
    }

    // MARK: - Another file

    @Test func anotherFileKeepsTheCopyAndFollowsNoMore() throws {
        var project = Project(inputs: [Self.input(following: Self.car)])
        let before = try Self.settings(project)
        #expect(project.inputs[0].relinkProcessing(.asBefore, inForce: Self.car) == false)
        #expect(try Self.settings(project) == before)
        #expect(project.inputs[0].relinkProcessing(.other, inForce: Self.car) == true)
        let kept = try Self.settings(project)
        #expect(kept.processing == before.processing && kept.leavesPositionsAsRecorded, "it is read as it was")
        #expect(project.followProcessing { _ in DataProcessing() }.isEmpty)
        #expect(ProcessingSource(kept, isInLogbook: true) == .kept)
        #expect(ProcessingWording.explanation(.kept, kept).contains("relinked"))
        #expect(try Project.decode(try project.encoded()) == project)
        // Its session's own again: at once where that changes nothing, and else when the driver says so.
        #expect(project.inputs[0].relinkProcessing(.session, inForce: DataProcessing()) == false)
        #expect(try Self.settings(project) == kept)
        #expect(project.inputs[0].relinkProcessing(.session, inForce: Self.car) == false)
        #expect(try Self.settings(project) == before)
    }

    @Test func aFileWithItsOwnIsRelinkedAsItWas() throws {
        var project = Project(inputs: [Self.input()])
        let before = project
        #expect(project.inputs[0].relinkProcessing(.other, inForce: Self.car) == false)
        #expect(project == before)
    }

    // MARK: - The file

    /// Whatever the file says: no build before could follow. The step does it, and no decode default.
    @Test(arguments: [(22, false), (Project.currentSchemaVersion, true)])
    func aProjectThatSays22FollowsNothing(schema: Int, follows: Bool) throws {
        var root = try VideoMappingTests.root(Project(inputs: [Self.input(following: Self.car)]))
        root["schemaVersion"] = schema
        let project = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        let settings = try Self.settings(project)
        #expect(settings.followsLogbookProcessing == follows && project.schemaVersion == Project.currentSchemaVersion)
        #expect(settings.smoothingSeconds == 0.5 && settings.resampleHertz == 10, "its settings are its own")
        #expect(settings.calculatedFields == Self.fields && settings.logbookEntryID == Self.session)
    }

    @Test func whetherItFollowsIsAlwaysWritten() throws {
        for processing in [Self.car, nil] {
            let text = String(
                bytes: try Project(inputs: [Self.input(following: processing)]).encoded(), encoding: .utf8)
            #expect(text?.contains("\"followsLogbookProcessing\" : \(processing != nil)") == true)
        }
    }
}
