import Foundation
import Testing

@testable import ProjectModel

@Suite("Compare Laps layout (#154)")
struct CompareLapsLayoutTests {
    let video = Input(label: "Cam", source: MediaReference(path: "/tmp/c.mp4"), kind: .video(VideoInputSettings()))
    let otherVideo = Input(
        label: "Cam 2", source: MediaReference(path: "/tmp/d.mp4"), kind: .video(VideoInputSettings()))
    let data = Input(label: "Log", source: MediaReference(path: "/tmp/l.csv"), kind: .data(DataInputSettings()))
    let otherData = Input(label: "Log 2", source: MediaReference(path: "/tmp/m.csv"), kind: .data(DataInputSettings()))

    func settings(_ layout: LapComparisonLayout = .sideBySide) -> LapComparisonSettings {
        LapComparisonSettings(
            lap: .init(dataInputID: data.id, videoInputID: video.id, lap: 7),
            comparedLap: .init(dataInputID: otherData.id, videoInputID: otherVideo.id, lap: 3), layout: layout)
    }

    @Test func eachLapGetsItsPictureAndReadoutsAndTheDeltaSitsBetween() throws {
        var project = Project(
            inputs: [video, otherVideo, data, otherData],
            displayObjects: [DisplayObject(label: "Old", inputID: nil, frame: .full, kind: .text(TextParams()))])
        project.compareLaps(settings(), lapRange: 100...192.5)
        #expect(project.lapComparison == settings())
        #expect(project.export.range == .span(start: 100, end: 192.5))
        #expect(!project.displayObjects.contains { $0.label == "Old" })
        // The lap's objects read its own inputs; the compared lap's read the others and follow it.
        let lap = project.displayObjects.filter { !$0.followsComparedLap && $0.label != "Delta" }
        let compared = project.displayObjects.filter(\.followsComparedLap)
        #expect(lap.count == 3 && compared.count == 3)
        #expect(Set(lap.compactMap(\.inputID)) == [video.id, data.id])
        #expect(Set(compared.compactMap(\.inputID)) == [otherVideo.id, otherData.id])
        // Side by side: two 16:9 halves.
        let pictures = project.videoObjects.map(\.frame)
        #expect(pictures.map(\.x) == [0, 0.5] && pictures.allSatisfy { $0.width == 0.5 && $0.height == 0.5 })
        let delta = try #require(project.displayObjects.first { $0.label == "Delta" })
        guard case .timer(let timer) = delta.kind else {
            Issue.record("the delta is not a timer")
            return
        }
        #expect(timer.mode == .deltaToBest && timer.deltaReference == .comparedLap)
    }

    @Test func stackedPutsOnePictureAboveTheOther() {
        var project = Project(inputs: [video, otherVideo, data, otherData])
        project.compareLaps(settings(.stacked), lapRange: nil)
        #expect(project.videoObjects.map(\.frame.y) == [0, 0.5])
        #expect(project.export.range == ExportSettings.hd1080.range)
    }

    @Test func stoppingKeepsTheLapAndDropsTheComparedLap() {
        var project = Project(inputs: [video, otherVideo, data, otherData])
        project.compareLaps(settings(), lapRange: nil)
        project.stopComparingLaps()
        #expect(project.lapComparison == nil)
        #expect(!project.displayObjects.contains { $0.followsComparedLap })
        #expect(project.videoObjects.count == 1)
    }

    @Test func aProjectSavedBeforeComparingOpensAsNotComparing() throws {
        var project = Project(inputs: [video, data])
        project.displayObjects = [
            DisplayObject(label: "v", inputID: video.id, frame: .full, kind: .video(VideoObjectParams()))
        ]
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        json["lapComparison"] = nil
        var objects = try #require(json["displayObjects"] as? [[String: Any]])
        objects[0]["followsComparedLap"] = nil
        json["displayObjects"] = objects
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(opened.lapComparison == nil)
        #expect(opened.displayObjects.first?.followsComparedLap == false)
        // And a comparing project keeps its comparison through a save.
        project.compareLaps(settings(), lapRange: nil)
        #expect(try Project.decode(try project.encoded()).lapComparison == settings())
    }
}

/// #870: a comparison opened on the frame that holds the lap's start showed both timers on the
/// laps before — that frame began before the start. It opens on the first frame inside the lap.
@Suite("The first frame of a lap (#870)")
struct FirstFrameOfLapTests {
    @Test func aStartBetweenTwoFramesOpensOnTheLaterOne() {
        let sync = SyncSettings.identity
        // At 30 fps frames stand at 12.0, 12.0333…; a lap starting at 12.01 is in the second.
        let frame = sync.firstFrame(reaching: 12.01, frameRate: 30)
        #expect(abs(frame - 361.0 / 30) < 1e-12)
        #expect(sync.inputTime(forProjectTime: frame) >= 12.01)
        // And never the frame before, which is in the lap before.
        #expect(frame - 1.0 / 30 < 12.01)
    }

    @Test func aStartOnAFrameOpensOnThatFrame() {
        let sync = SyncSettings.identity
        #expect(sync.firstFrame(reaching: 1.4, frameRate: 30) == 1.4)
        #expect(sync.firstFrame(reaching: 0, frameRate: 25) == 0)
        #expect(sync.firstFrame(reaching: 2, frameRate: 60) == 2)
    }

    @Test func theFrameReadBackThroughTheSyncIsInTheLap() {
        // An input that starts partway through the project, at a speed that does not divide evenly:
        // every lap start, read back from the frame chosen, is reached, and the frame before is not.
        let sync = SyncSettings(startPositionInInput: 3.217, offsetInProject: 1.123, playSpeed: 1.1)
        for step in 0..<500 {
            let lapStart = 3.217 + Double(step) * 0.0731
            let frame = sync.firstFrame(reaching: lapStart, frameRate: 29.97)
            #expect(sync.inputTime(forProjectTime: frame) >= lapStart)
            #expect(sync.inputTime(forProjectTime: frame - 1.0 / 30) < lapStart)
            // On the composition's grid: 29.97 runs on a grid of thirtieths.
            #expect(abs(frame * 30 - (frame * 30).rounded()) < 1e-6)
        }
    }

    @Test func neverBeforeTheProjectStarts() {
        let sync = SyncSettings(startPositionInInput: 10, offsetInProject: -2, playSpeed: 1)
        #expect(sync.firstFrame(reaching: 5, frameRate: 30) == 0)
    }
}
