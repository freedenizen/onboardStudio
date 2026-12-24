import Foundation
import Testing

@testable import ProjectModel

/// Clips just added to a session, and edits of a clip that follows (#930).
@Suite("Laying out a session's clips (#930)")
struct SessionLayoutTests {
    static let session = SeatingTests.session
    static let lineUps = SeatingTests.lineUps

    /// Two cameras of a session as New Video adds them, both filling the frame, and its data.
    static func added(_ clips: [Input], data: Input = SeatingTests.data()) -> Project {
        var project = Project(inputs: clips + [data])
        for clip in clips {
            var object = DisplayObject.makeDefault(kind: .video(VideoObjectParams()), inputID: clip.id, index: 0)
            object.frame = .full
            project.displayObjects.append(object)
        }
        return project
    }

    static func lengths(_ project: Project, _ seconds: Double = 60) -> [InputID: Double] {
        Dictionary(project.videoInputs.map { ($0.id, seconds) }) { first, _ in first }
    }

    static func cameras() -> [Input] {
        [SeatingTests.clip(SeatingTests.rear, "rear"), SeatingTests.clip(SeatingTests.front, "front")]
    }

    @Test func theEarliestClipIsAtTheStartAndTheSecondCameraBesideIt() {
        var project = Self.added(Self.cameras())
        let ids = project.videoInputs.map(\.id)
        let changes = project.layOut(
            Set(ids), of: Self.session, lineUps: Self.lineUps, lengths: Self.lengths(project))
        #expect(changes.isEmpty, "clips just added have not moved")
        #expect(project.videoInputs.map(\.sync.offsetInProject) == [7.5, 0])
        #expect(abs(project.inputs[2].sync.inputTime(forProjectTime: 0) - 100) < 1e-9)
        let frames = ids.map { id in project.displayObjects.first { $0.inputID == id }?.frame }
        #expect(frames[0] == .full && frames[1] == LayoutPreset.pictureInPicture.frames(count: 2)[1])
        // Laid out once, it follows from then on, and that changes nothing.
        let laid = project
        #expect(project.follow(Self.session, lineUps: Self.lineUps).isEmpty && project == laid)
    }

    @Test func clipsRecordedOneAfterTheOtherBothFillTheFrame() {
        var project = Self.added([
            SeatingTests.clip(SeatingTests.front, "front"), SeatingTests.clip(SeatingTests.rear, "later"),
        ])
        let ids = Set(project.videoInputs.map(\.id))
        project.layOut(
            ids, of: Self.session, lineUps: [SeatingTests.front: 100, SeatingTests.rear: 159.5],
            lengths: Self.lengths(project))
        #expect(project.videoInputs.map(\.sync.offsetInProject) == [0, 59.5])
        #expect(project.displayObjects.allSatisfy { $0.frame == .full })
    }

    @Test func aFrameTheDriverChoseIsKept() {
        var project = Self.added(Self.cameras())
        let half = UnitRect(x: 0.5, y: 0, width: 0.5, height: 1)
        project.displayObjects[1].frame = half
        project.layOut(
            Set(project.videoInputs.map(\.id)), of: Self.session, lineUps: Self.lineUps,
            lengths: Self.lengths(project))
        #expect(project.displayObjects.map(\.frame) == [.full, half])
    }

    /// A clip added to a session that is here already comes to it, and the rest stays.
    @Test func aClipJoinsASessionInPlace() {
        var project = Self.added([SeatingTests.clip(SeatingTests.front, "front")])
        project.layOut(
            Set(project.videoInputs.map(\.id)), of: Self.session, lineUps: Self.lineUps,
            lengths: Self.lengths(project))
        let before = project
        let rear = SeatingTests.clip(SeatingTests.rear, "rear", SyncSettings(offsetInProject: 60))
        project.inputs.append(rear)
        let changes = project.layOut(
            [rear.id], of: Self.session, lineUps: Self.lineUps, lengths: Self.lengths(project))
        #expect(changes.isEmpty && Array(project.inputs.prefix(2)) == before.inputs)
        #expect(project.inputs[2].sync.offsetInProject == 7.5)
    }

    /// After a title at the front, the session starts where its clip was put.
    @Test func aSessionAfterATitleStaysAfterIt() {
        var title = SeatingTests.clip(SeatingTests.front, "front")
        title.id = InputID()
        title.logbookClip = nil
        var project = Self.added([
            title, SeatingTests.clip(SeatingTests.front, "front", SyncSettings(offsetInProject: 10)),
        ])
        project.layOut(
            [project.inputs[1].id], of: Self.session, lineUps: Self.lineUps, lengths: Self.lengths(project))
        #expect(project.videoInputs.map(\.sync.offsetInProject) == [0, 10])
        #expect(abs(project.inputs[2].sync.inputTime(forProjectTime: 10) - 100) < 1e-9)
    }

    @Test func aClipNothingLinesUpGoesAfterTheRest() {
        var project = Self.added([
            SeatingTests.clip(SeatingTests.front, "front"), SeatingTests.clip(SeatingTests.rear, "rear"),
        ])
        let ids = Set(project.videoInputs.map(\.id))
        project.layOut(
            ids, of: Self.session, lineUps: [SeatingTests.front: 100], lengths: Self.lengths(project))
        #expect(project.videoInputs.map(\.sync.offsetInProject) == [0, 60])
        // Alone, it stays where it is.
        var alone = Self.added([SeatingTests.clip(SeatingTests.front, "front")])
        let before = alone
        alone.layOut(
            Set(alone.videoInputs.map(\.id)), of: Self.session, lineUps: [:], lengths: Self.lengths(alone))
        #expect(alone == before)
    }

    // MARK: - Edits

    @Test func aMoveATrimAndASpeedTakeTheSessionAlong() {
        let edits: [(inout Input) -> Void] = [
            { $0.sync.offsetInProject += 12 }, { $0.sync.startPositionInInput = 3 }, { $0.sync.playSpeed = 0.5 },
            { input in
                guard case .video(var settings) = input.kind else { return }
                settings.trim.start = 4
                input.kind = .video(settings)
            },
        ]
        for edit in edits {
            for index in [0, 1] {
                var project = SeatingTests.seated()
                project.updateInStep(project.inputs[index].id, edit)
                SeatingTests.expectInStep(project)
            }
        }
    }

    @Test func otherEditsMoveNothing() {
        var project = SeatingTests.seated()
        let before = project
        project.updateInStep(project.inputs[0].id) { $0.label = "Front" }
        #expect(project.inputs.map(\.sync) == before.inputs.map(\.sync))
        // One that stops following moves alone from there.
        project.updateInStep(project.inputs[0].id) {
            $0.logbookClip = nil
            $0.sync.offsetInProject = 50
        }
        #expect(project.inputs.dropFirst().map(\.sync) == before.inputs.dropFirst().map(\.sync))
    }

    // MARK: - Words

    @Test func whatMovedIsSaidPlainly() {
        let two = [
            FollowingWording.Move(clip: "front", seconds: -72), FollowingWording.Move(clip: "rear", seconds: 0.001),
        ]
        let words = FollowingWording.moved(two)
        #expect(words.contains("“front” 1:12 earlier") && words.contains("“rear” less than 0.01 s later"), "\(words)")
    }

    @Test func theQuestionSaysWhatKeepingChanges() {
        let question = FollowQuestion(
            moves: [FollowingWording.Move(clip: "front", seconds: 0.5)], notLinedUp: [], staying: ["title"], own: [:])
        let words = FollowingWording.words(question, canKeep: true)
        #expect(words.contains("“front” starts 0.5 s later"))
        for shown in ["Coaching", "the Analysis picture", "every other video"] { #expect(words.contains(shown)) }
        #expect(words.contains("“title” is not in the Logbook"))
        #expect(!FollowingWording.words(question, canKeep: false).contains("Coaching"))
        #expect(FollowingWording.words(question, canKeep: false, isOwnRecording: true).contains("the clip itself"))
    }
}
