import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: which clip of a session has the picture of a moment, and what is said where none does.
@Suite("The clip that has a moment (#934)")
struct ClipAtMomentTests {
    static let entry = LogbookEntry(
        file: LogbookEntry.SourceFile(path: "/logs/day.csv", contentHash: "x", byteCount: 9, importerID: "test"))
    /// Ten minutes with no clock.
    static let session = TelemetrySession(
        info: SessionInfo(sourceFormat: "test"),
        channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 600], values: [1, 2])])

    static func clip(_ name: String, at start: Double?, for seconds: Double? = 100) -> ClipRecord {
        ClipRecord(
            path: "/clips/\(name).MP4", byteCount: 5, fingerprint: name, durationSeconds: seconds,
            sessionID: entry.id, matchedBy: .byHand,
            lineUp: start.map { ClipRecord.LineUp(sessionID: entry.id, sessionTime: $0, origin: .byHand) })
    }

    static func clips(
        _ records: [ClipRecord], stretch: ClosedRange<Double> = 0...600, isLap: Bool = true,
        lineUps: [UUID: MissingPicture.LineUp] = [:]
    ) -> ClipsOnDrive {
        ClipsOnDrive(records, of: entry, session: session, stretch: stretch, isLap: isLap, lineUps: lineUps)
    }

    /// "A 12": the clip shown and how far into it; or why none is.
    static func shown(_ clips: ClipsOnDrive, at moment: Double?) -> String {
        switch clips.answer(at: moment) {
        case .picture(let clip, let seconds): "\(clip.name.prefix(1)) \(Int(seconds))"
        case .none(let why): "\(why)"
        }
    }

    @Test func theClipRunningThenIsShown() {
        // Not in the order they were recorded.
        let clips = Self.clips([Self.clip("B", at: 150), Self.clip("A", at: -20)])
        #expect(Self.shown(clips, at: 0) == "A 20")
        #expect(Self.shown(clips, at: 79) == "A 99")
        #expect(Self.shown(clips, at: 150) == "B 0")
        #expect(!clips.hasSeveralCameras && clips.whyNone == nil)
        // As long as its files are, which its record may not know.
        var unknown = Self.clips([Self.clip("A", at: 0, for: nil)])
        unknown.opened(unknown.clips[0].id, duration: 50)
        #expect(Self.shown(unknown, at: 49) == "A 49" && Self.shown(unknown, at: 50) == "notThen")
    }

    @Test func betweenTwoClipsThereIsNone() {
        let clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 150)])
        #expect(Self.shown(clips, at: 100) == "notThen")
        #expect(Self.shown(clips, at: 120) == "notThen")
        #expect(Self.shown(clips, at: nil) == "notCrossed")
        // None of them has any of the lap looked at; of a whole drive that is not said.
        #expect(Self.shown(Self.clips([Self.clip("A", at: 0)], stretch: 200...300), at: 250) == "notCovered")
        #expect(
            Self.shown(Self.clips([Self.clip("A", at: 0)], stretch: 200...300, isLap: false), at: 250) == "notThen")
    }

    @Test func twoCamerasAtOnceAreBothOffered() {
        let clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)])
        #expect(clips.hasSeveralCameras)
        #expect(clips.offered(at: 70).map(\.name) == ["A.MP4", "B.MP4"])
        #expect(clips.offered(at: 20).map(\.name) == ["A.MP4"])
        #expect(Self.shown(clips, at: 70) == "A 70", "the first to start, until one is chosen")
        // One after the other, by clocks that are off by less than a second.
        #expect(!Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 99.5)]).hasSeveralCameras)
        // Not on the lap looked at.
        #expect(!Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)], stretch: 110...140).hasSeveralCameras)
        // One of them cannot be shown.
        var one = clips
        one.failed(one.clips[0].id, .notFound)
        #expect(!one.hasSeveralCameras && Self.shown(one, at: 70) == "B 20")
    }

    @Test func theCameraChosenStaysWhereItRuns() {
        var clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)])
        clips.chosen = clips.clips[1].id
        #expect(Self.shown(clips, at: 70) == "B 20")
        #expect(Self.shown(clips, at: 20) == "A 20", "where it does not run the other is shown")
        #expect(Self.shown(clips, at: 80) == "B 30")
    }

    /// What the pop-up of cameras has chosen is always one of those it offers.
    @Test func theCameraShownIsOneOfThoseOffered() {
        var clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)])
        #expect(clips.shown(at: 70)?.name == "A.MP4")
        clips.chosen = clips.clips[1].id
        #expect(clips.shown(at: 70)?.name == "B.MP4")
        for moment in [-5.0, 20, 70, 120, 200] {
            let shown = clips.shown(at: moment)
            #expect((shown == nil) == clips.offered(at: moment).isEmpty, "\(moment)")
            #expect(shown.map { clips.offered(at: moment).contains($0) } ?? true, "\(moment)")
        }
        #expect(clips.shown(at: 200) == nil)
    }

    @Test func aClipThatNothingPlacesIsNotShown() {
        let loose = Self.clip("A", at: nil)
        #expect(Self.clips([loose]).whyNone == .notLinedUp)
        #expect(Self.shown(Self.clips([loose]), at: 10) == "notLinedUp")
        #expect(Self.clips([loose], lineUps: [loose.id: .noMatch]).whyNone == .couldNotLineUp)
        #expect(Self.clips([loose], lineUps: [loose.id: .fileMissing]).whyNone == .notFound)
        // Being lined up now, its picture is on the way.
        let working = Self.clips([loose], lineUps: [loose.id: .working])
        #expect(working.whyNone == nil && Self.shown(working, at: 10) == "liningUp")
        // Another clip is shown where it runs.
        let both = Self.clips([loose, Self.clip("B", at: 0)])
        #expect(both.whyNone == nil && Self.shown(both, at: 10) == "B 10" && Self.shown(both, at: 200) == "notThen")
        #expect(Self.clips([]).whyNone == .noVideo)
    }

    /// The session was read from the clip: it begins with it, whatever a clock says or does not.
    @Test func theSessionsOwnRecordingNeedsNoLineUp() {
        let entry = LogbookEntry(
            file: LogbookEntry.SourceFile(
                path: "/clips/GX010001.MP4", contentHash: "x", byteCount: 5, importerID: "gopro"))
        let own = ClipRecord(
            path: entry.file.path, byteCount: 5, fingerprint: "x", durationSeconds: 100, hasGPS: true,
            sessionID: entry.id, matchedBy: .clock)
        let clips = ClipsOnDrive([own], of: entry, session: Self.session, stretch: 0...90, isLap: true)
        #expect(clips.whyNone == nil && clips.clips[0].start == 0 && clips.clips[0].placement == .ownSession)
        #expect(Self.shown(clips, at: 12) == "G 12")
    }

    @Test func aMissingFileIsNamedOnlyWhereItAloneRuns() {
        var clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)])
        clips.failed(clips.clips[0].id, .notFound)
        #expect(Self.shown(clips, at: 20) == "notFound")
        #expect(Self.shown(clips, at: 70) == "B 20")
        #expect(Self.shown(clips, at: 200) == "notThen")
        #expect(clips.whyNone == nil)
        // With none to show it is said for all, and before that another is not lined up.
        clips.failed(clips.clips[1].id, .unreadable)
        #expect(clips.whyNone == .notFound && Self.shown(clips, at: 200) == "notFound")
        var last = Self.clips([Self.clip("A", at: nil), Self.clip("B", at: 0)])
        last.failed(last.clips[0].id, .unreadable)
        #expect(last.whyNone == .unreadable)
    }

    /// A later file of the recording is missing (#1086): only its moments have no picture, and another camera that has
    /// them is shown.
    @Test func aMissingLaterFileIsNamedWhereItRan() {
        var clips = Self.clips([Self.clip("A", at: 0), Self.clip("B", at: 50)])
        clips.opened(clips.clips[0].id, duration: 100, missing: MissingFiles(names: ["A2.MP4"], start: 30, end: 70))
        #expect(Self.shown(clips, at: 20) == "A 20" && Self.shown(clips, at: 70) == "A 70")
        #expect(clips.answer(at: 40) == .none(.filesNotFound(["A2.MP4"])))
        #expect(Self.shown(clips, at: 60) == "B 10" && clips.whyNone == nil)
    }

    @Test func thePictureSaysWhatItIsOfAndHowFarToTrustIt() {
        var byClock = Self.clips([Self.clip("GX010037", at: 0)]).clips[0]
        var caption = PictureCaption(place: "gate 2", clip: byClock, into: 42.3, isLap: true)
        #expect(caption.words == "At gate 2. Lined up by hand.")
        #expect(caption.label == "Picture from GX010037.MP4 at gate 2, 0:42.30 into the lap")
        caption = PictureCaption(place: "the dot", clip: byClock, into: -0.02, isLap: false)
        #expect(caption.label == "Picture from GX010037.MP4 at the dot, 0:00.00 into the drive")
        let record = ClipRecord(
            path: "/clips/A.MP4", byteCount: 5, fingerprint: "a", durationSeconds: 100,
            recordedAt: Date(timeIntervalSince1970: 1_700_000_010), clock: "GoPro GPS clock", sessionID: Self.entry.id,
            matchedBy: .clock)
        let timed = TelemetrySession(
            info: SessionInfo(sourceFormat: "test", createdAt: Date(timeIntervalSince1970: 1_700_000_000)),
            channels: Array(Self.session.channels.values))
        byClock = ClipsOnDrive([record], of: Self.entry, session: timed, stretch: 0...600, isLap: true).clips[0]
        #expect(byClock.start == 10)
        #expect(
            PictureCaption(place: "gate 2", clip: byClock, into: 1, isLap: true).words
                == "At gate 2. Lined up by the camera's clock (GoPro GPS clock).")
    }
}
