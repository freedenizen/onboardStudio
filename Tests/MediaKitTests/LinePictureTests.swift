import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A session of a hundred seconds, and clips lined up with it by hand.
enum ClipLinesUp {
    static let entry = LogbookEntry(
        file: LogbookEntry.SourceFile(path: "/logs/day.csv", contentHash: "x", byteCount: 9, importerID: "test"))
    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test"),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 100], values: [1, 2])])

    static func clip(_ name: String, at start: Double) -> ClipRecord {
        ClipRecord(
            path: "/clips/\(name).MP4", byteCount: 5, fingerprint: name, durationSeconds: 50, sessionID: entry.id,
            matchedBy: .byHand,
            lineUp: ClipRecord.LineUp(sessionID: entry.id, sessionTime: start, origin: .byHand))
    }

    static func onDrive(_ clips: [ClipRecord]) -> ClipsOnDrive {
        ClipsOnDrive(clips, of: entry, session: session, stretch: 0...100, isLap: true)
    }
}

/// #934: the picture beside a line while it is placed, and what is said of it.
@Suite("The picture of the place touched last (#934)")
@MainActor
struct LinePictureTests {
    /// A clip lined up at the start of the session, whose frames come when they are let go.
    struct Held {
        let log = StillsLog()
        /// Each clip that was opened, and whether its disk was to be mounted.
        let opened = StillsLog()
        let reader: HeldStills
        let picture: LinePicture

        @MainActor init(patience: Duration = .seconds(60)) {
            let reader = HeldStills(log, duration: 50)
            self.reader = reader
            let opener: ClipStills.Opener = { [opened] clip, mounting in
                opened.add("\(clip.name)\(mounting ? ", mounting" : "")")
                return reader
            }
            picture = LinePicture(stills: ClipStills(opener: opener), patience: patience)
        }

        @MainActor func open(_ clips: [ClipRecord] = [ClipLinesUp.clip("A", at: 0)]) async {
            await picture.open(ClipLinesUp.onDrive(clips), clips)
        }
    }

    @Test func aSessionWithoutAClipHasNoRoomForAPicture() async {
        let held = Held()
        #expect(!held.picture.hasRoom)
        await held.open([])
        held.picture.show("the dot", at: 10)
        #expect(!held.picture.hasRoom && held.picture.clips == nil && held.picture.missing == nil)
    }

    /// Along a drag the picture is of a moment ago: so are its words.
    @Test func theWordsAreOfThePictureShown() async {
        let held = Held(patience: .milliseconds(20))
        let picture = held.picture
        await held.open()
        #expect(picture.hasRoom && picture.picture == nil && picture.missing == nil)
        picture.show("the dot", at: 10)
        held.reader.release()
        await ClipStillsTests.waitUntil { picture.picture != nil }
        #expect(picture.picture?.caption.place == "the dot" && picture.picture?.caption.into == 10)
        #expect(!picture.isLate)

        picture.show("gate 1", at: 20)
        picture.show("gate 2", at: 30)
        await ClipStillsTests.waitUntil { picture.isLate }
        #expect(picture.isLate && picture.picture?.caption.place == "the dot")
        held.reader.release()
        await ClipStillsTests.waitUntil { picture.picture?.caption.place != "the dot" }
        // Both asked for before the reading began, so only the last is read.
        #expect(picture.picture?.caption.place == "gate 2" && picture.picture?.caption.into == 30)
        #expect(!picture.isLate && picture.moment == 30)
        #expect(held.log.lines == ["read 10", "ended 10", "read 30", "ended 30"])
    }

    /// A frame read on the way is shown, as what it is.
    @Test func aPlacePassedThroughIsNamedAsItself() async {
        let held = Held()
        await held.open()
        held.picture.show("the dot", at: 10)
        await ClipStillsTests.waitUntil { !held.log.lines.isEmpty }
        held.picture.show("gate 1", at: 20)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture != nil }
        #expect(held.picture.picture?.caption.place == "the dot" && held.picture.picture?.caption.into == 10)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture?.caption.place == "gate 1" }
        #expect(held.picture.picture?.caption.into == 20)
    }

    /// The gates are numbered again once the laps are counted: the picture is the same.
    @Test func theSameFrameUnderAnotherNameIsNotReadAgain() async {
        let held = Held()
        await held.open()
        held.picture.show("gate 1", at: 10)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture != nil }
        held.picture.show("gate 2", at: 10)
        #expect(held.picture.picture?.caption.place == "gate 2")
        #expect(held.log.lines == ["read 10", "ended 10"])
    }

    /// A picture that is read when the place has none any more is not shown.
    @Test func aPlaceWithoutAPictureSaysWhyAndKeepsNone() async {
        let held = Held()
        await held.open()
        held.picture.show("the dot", at: 10)
        await ClipStillsTests.waitUntil { !held.log.lines.isEmpty }
        held.picture.show("the start/finish line", at: nil)
        #expect(held.picture.missing == .notCrossed && held.picture.moment == 10)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.log.lines.count == 2 }
        try? await Task.sleep(for: .milliseconds(20))
        #expect(held.picture.picture == nil && held.picture.hasRoom)
        held.picture.show("the dot", at: 60)
        #expect(held.picture.missing == .notThen)
        held.picture.show("the dot", at: 10)
        #expect(held.picture.missing == nil)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture != nil }
        #expect(held.picture.picture?.caption.into == 10)
    }

    @Test func aClipWhoseFileIsGoneLeavesTheMapItsRoom() async {
        let picture = LinePicture(
            stills: ClipStills { _, _ throws(RecordingAsset.OpeningProblem) in throw .fileMissing })
        let clip = ClipLinesUp.clip("A", at: 0)
        await picture.open(ClipLinesUp.onDrive([clip]), [clip])
        #expect(!picture.hasRoom && picture.clips?.whyNone == .notFound && !picture.isOpening)
        let unreadable = LinePicture(
            stills: ClipStills { _, _ throws(RecordingAsset.OpeningProblem) in throw .unreadable })
        await unreadable.open(ClipLinesUp.onDrive([clip]), [clip])
        #expect(!unreadable.hasRoom && unreadable.clips?.whyNone == .unreadable)
    }

    /// The place there is when the clips are open is shown then, and a camera chosen shows it at once.
    @Test func whatWasAskedForWhileOpeningIsShownAfter() async {
        let held = Held()
        held.picture.show("the start/finish line", at: 45)
        await held.open([ClipLinesUp.clip("A", at: 0), ClipLinesUp.clip("B", at: 40)])
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture != nil }
        #expect(held.picture.picture?.caption.clip.name == "A.MP4")
        #expect(held.picture.picture?.caption.place == "the start/finish line")
        held.picture.choose(held.picture.clips?.offered(at: 45).last?.id)
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture?.caption.clip.name == "B.MP4" }
        #expect(held.log.lines == ["read 45", "ended 45", "read 5", "ended 5"])
    }

    /// Opening the sheet asks nobody for a server's password.
    @Test func noDiskIsMountedForAClip() async {
        let held = Held()
        await held.open([ClipLinesUp.clip("A", at: 0), ClipLinesUp.clip("B", at: 40)])
        #expect(held.opened.lines == ["A.MP4", "B.MP4"])
    }

    /// Another clip of the session is lined up at last: it is opened, and nothing else changes.
    @Test func openingAgainKeepsTheCameraAndOpensOnlyWhatIsNew() async {
        let held = Held()
        let (first, second) = (ClipLinesUp.clip("A", at: 0), ClipLinesUp.clip("B", at: 10))
        await held.open([first, second])
        held.picture.show("the dot", at: 20)
        held.picture.choose(second.id)
        await held.open([first, second, ClipLinesUp.clip("C", at: 45)])
        #expect(held.opened.lines == ["A.MP4", "B.MP4", "C.MP4"])
        #expect(held.picture.clips?.chosen == second.id && held.picture.clips?.clips.count == 3)
        #expect(held.picture.clips?.shown(at: 20)?.id == second.id)
        held.reader.release()
        held.reader.release()
        await ClipStillsTests.waitUntil { held.picture.picture?.caption.clip.id == second.id }
        #expect(held.picture.picture?.caption.clip.name == "B.MP4" && held.picture.picture?.caption.into == 20)
    }

    /// Where a recording's sound is longer than its picture, its last moments have none.
    @Test func aMomentWithoutAFrameIsNotShown() async {
        struct NoFrames: ClipStillReading {
            let duration = 50.0
            func still(at seconds: Double) async throws -> CGImage { throw CocoaError(.fileReadUnknown) }
        }
        let picture = LinePicture(stills: ClipStills { _, _ in NoFrames() })
        let clip = ClipLinesUp.clip("A", at: 0)
        await picture.open(ClipLinesUp.onDrive([clip]), [clip])
        picture.show("the dot", at: 49.9)
        #expect(picture.missing == nil)
        await ClipStillsTests.waitUntil { picture.missing != nil }
        #expect(picture.missing == .notThen && picture.picture == nil && !picture.isLate && picture.hasRoom)
    }
}
