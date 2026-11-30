import Foundation
import Testing

@testable import ProjectModel

/// A video added to a project fills the frame (#705).
@Suite struct FrameFillingTests {
    func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    func video(_ label: String, _ settings: VideoInputSettings = VideoInputSettings()) -> Input {
        Input(label: label, source: MediaReference(path: "/tmp/\(label).mp4"), kind: .video(settings))
    }

    /// A project of `videos`, each shown in `frames` (the whole frame unless said).
    func project(
        _ videos: [Input], frames: [UnitRect] = [], settings: ProjectSettings = ProjectSettings()
    ) -> Project {
        let objects = videos.enumerated().map { index, input in
            DisplayObject(
                label: input.label, inputID: input.id, frame: index < frames.count ? frames[index] : .full,
                kind: .video(VideoObjectParams()))
        }
        return Project(settings: settings, inputs: videos, displayObjects: objects)
    }

    func crop(of input: Input, in project: Project) -> CropInsets? {
        guard case .video(let settings) = project.input(input.id)?.kind else { return nil }
        return settings.crop
    }

    let fourThree = PictureSize(width: 1440, height: 1080)
    let wide = PictureSize(width: 1920, height: 1080)

    // MARK: The crop itself

    @Test func aFourThreePictureLosesAnEighthTopAndBottomInAWideFrame() throws {
        let crop = try #require(FrameFilling.crop(pictureAspect: 4.0 / 3, boxAspect: 16.0 / 9))
        #expect(close(crop.top, 0.125) && close(crop.bottom, 0.125))
        #expect(crop.left == 0 && crop.right == 0)
        #expect(close(FrameFilling.kept(crop), 0.75))
    }

    @Test func aWidePictureLosesItsSidesInAFourThreeFrame() throws {
        let crop = try #require(FrameFilling.crop(pictureAspect: 16.0 / 9, boxAspect: 4.0 / 3))
        #expect(close(crop.left, 0.125) && close(crop.right, 0.125))
        #expect(crop.top == 0 && crop.bottom == 0)
    }

    @Test func aPictureOfTheFramesShapeIsLeftAlone() {
        #expect(FrameFilling.crop(pictureAspect: 16.0 / 9, boxAspect: 16.0 / 9) == nil)
        // A file padded to a multiple of sixteen lines is the same shape to the eye.
        #expect(FrameFilling.crop(pictureAspect: 1920.0 / 1088, boxAspect: 16.0 / 9) == nil)
    }

    @Test func aPictureThatWouldLoseMostOfItselfIsLeftWhole() {
        // A phone held upright, in a wide frame, would keep a third of what it filmed.
        #expect(FrameFilling.crop(pictureAspect: 9.0 / 16, boxAspect: 16.0 / 9) == nil)
        // A camera's tall 8:7 keeps about two thirds, and is filled.
        #expect(FrameFilling.crop(pictureAspect: 8.0 / 7, boxAspect: 16.0 / 9) != nil)
    }

    // MARK: Which video is filled

    @Test func aNewProjectsCameraFillsTheFrame() throws {
        let camera = video("camera")
        var made = project([camera])
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: fourThree])
        #expect(filled)
        let crop = try #require(crop(of: camera, in: made))
        #expect(close(crop.top, 0.125) && close(crop.bottom, 0.125) && crop.left == 0 && crop.right == 0)
        // What is left has the frame's shape, so nothing is fitted with bars.
        let shown = try #require(
            FramingEditing.pictureAspect(width: fourThree.width, height: fourThree.height, crop: crop))
        #expect(FrameFilling.fills(pictureAspect: shown, boxAspect: made.outputAspect))
    }

    @Test func aCameraOfTheFramesShapeIsNotTouched() {
        let camera = video("camera")
        var made = project([camera])
        let before = made
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: wide])
        #expect(!filled)
        #expect(made == before)
    }

    @Test func aCameraTurnedOnItsSideIsCutAlongItsOwnEdges() throws {
        var settings = VideoInputSettings()
        settings.rotation = 90
        let camera = video("camera", settings)
        var made = project([camera])
        // 1080 × 1440 on disk, shown turned: 4:3 on screen, so its top and bottom go — which are
        // the file's left and right.
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: PictureSize(width: 1080, height: 1440)])
        #expect(filled)
        let crop = try #require(crop(of: camera, in: made))
        #expect(close(crop.left, 0.125) && close(crop.right, 0.125) && crop.top == 0 && crop.bottom == 0)
    }

    @Test func aVideoAlreadyCroppedKeepsItsCrop() {
        var settings = VideoInputSettings()
        settings.crop = CropInsets(top: 0.05)
        let camera = video("camera", settings)
        var made = project([camera])
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: fourThree])
        #expect(!filled)
        #expect(crop(of: camera, in: made) == CropInsets(top: 0.05))
    }

    @Test func aVideoInAPartOfTheFrameIsLeftWhole() {
        // Picture-in-picture, or the band a template for a phone shows the camera in.
        let camera = video("camera")
        let inset = UnitRect(x: 0.6, y: 0.6, width: 0.35, height: 0.35)
        var made = project([camera], frames: [inset])
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: fourThree])
        #expect(!filled)
    }

    @Test func aProjectWhoseSharedFrameTrimsEdgesFramesItsVideosItself() {
        var framing = CameraFraming.none
        framing.crop = CropInsets(top: 0.1)
        let camera = video("camera")
        var made = project([camera], settings: ProjectSettings(framing: framing))
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: fourThree])
        #expect(!filled)
    }

    @Test func aRecordingAddedToAProjectWithBarsKeepsThem() {
        // A project saved before this, its first recording fitted whole: the next is framed alike.
        let first = video("first")
        let second = video("second")
        var saved = project([first, second])
        let sizes = [first.id: fourThree, second.id: fourThree]
        let secondFilled = saved.fillFrame(withNew: second.id, sizes: sizes)
        #expect(!secondFilled)
        #expect(crop(of: second, in: saved) == CropInsets.none)
    }

    @Test func recordingsAddedTogetherAreAllFilled() {
        let first = video("first")
        let second = video("second")
        var made = project([first, second])
        let sizes = [first.id: fourThree, second.id: fourThree]
        let filled = made.fillFrame(withNew: first.id, sizes: sizes)
        #expect(filled)
        let secondFilled = made.fillFrame(withNew: second.id, sizes: sizes)
        #expect(secondFilled)
        #expect(crop(of: second, in: made) == crop(of: first, in: made))
    }

    @Test func anEarlierVideoThatCannotBeReadIsPassedOver() {
        let missing = video("missing")
        let camera = video("camera")
        var made = project([missing, camera])
        let filled = made.fillFrame(withNew: camera.id, sizes: [camera.id: fourThree])
        #expect(filled)
    }

    @Test func aVideoWhoseSizeIsNotKnownIsLeftAlone() {
        let camera = video("camera")
        var made = project([camera])
        let filled = made.fillFrame(withNew: camera.id, sizes: [:])
        #expect(!filled)
    }

    // MARK: A saved project

    @Test func openingASavedProjectCropsNothing() throws {
        // The fill is asked for when a video is added and at no other time: a project with bars,
        // saved and read back, has the crop it was saved with.
        let camera = video("camera")
        let saved = project([camera])
        var opened = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(saved))
        try opened.migrateIfNeeded()
        #expect(crop(of: camera, in: opened) == CropInsets.none)
    }
}
