import Foundation
import Testing

@testable import ProjectModel

/// #895: a chosen lap of a Logbook session with no picture says why, under the picture or where it
/// would be.
@Suite("Why a lap has no picture (#895)")
struct MissingPictureTests {
    private static let all: [MissingPicture] = [
        .liningUp, .couldNotLineUp, .notFound, .filesNotFound(["GX020001.MP4"]), .noVideo, .notCovered, .lengthUnknown,
        .notLinedUp, .unreadable, .notThen, .notCrossed,
    ]

    @Test("a line-up under way or failed is the reason before whether the session has clips")
    func lineUpFirst() {
        #expect(MissingPicture(lineUp: .working, sessionHasClips: true) == .liningUp)
        #expect(MissingPicture(lineUp: .noMatch, sessionHasClips: true) == .couldNotLineUp)
        #expect(MissingPicture(lineUp: .fileMissing, sessionHasClips: true) == .notFound)
    }

    @Test("with no line-up, a session's clips decide between no video and none covering the lap")
    func clipsDecide() {
        #expect(MissingPicture(lineUp: nil, sessionHasClips: false) == .noVideo)
        #expect(MissingPicture(lineUp: nil, sessionHasClips: true) == .notCovered)
    }

    @Test("each reason reads as a line naming the lap")
    func lines() {
        #expect(
            MissingPicture.liningUp.line(lap: "Lap 4")
                == "No picture of Lap 4: its clip is being lined up with it from its sound and movement.")
        #expect(MissingPicture.noVideo.line(lap: "Lap 4") == "No picture of Lap 4: its session has no clip.")
        #expect(
            MissingPicture.notFound.line(lap: "Lap 2")
                == "No picture of Lap 2: its clip could not be found where it was.")
        #expect(Set(Self.all.map { $0.line(lap: "L") }).count == Self.all.count)
    }

    /// A later file of a recording is missing (#1086): it is named, and so is every one.
    @Test func missingFilesAreNamed() {
        let one = MissingPicture.filesNotFound(["GX020001.MP4"])
        #expect(
            one.line(lap: "Lap 2")
                == "No picture of Lap 2: its clip's file GX020001.MP4 could not be found where it was.")
        #expect(
            one.wordsInSheet
                == "The clip's file GX020001.MP4 is not where the Logbook has it. Put it back or connect its disk, "
                + "then open this sheet again.")
        let several = MissingPicture.filesNotFound(["GX020001.MP4", "GX040001.MP4"])
        #expect(
            several.line(lap: "Lap 2")
                == "No picture of Lap 2: its clip's files GX020001.MP4 and GX040001.MP4 could not be found where they "
                + "were.")
        #expect(several.wordsInSheet.hasPrefix("The clip's files GX020001.MP4 and GX040001.MP4 are not where"))
    }

    /// What is looked at is cut to what has a picture, as at a recording's ends.
    @Test func aStretchIsCutAtTheMissingFiles() {
        let missing = MissingFiles(names: ["2"], start: 10, end: 20)
        #expect(missing.pictured(of: 2...5) == 2...5 && missing.pictured(of: 21...25) == 21...25)
        #expect(missing.pictured(of: 8...12) == 8...10 && missing.pictured(of: 18...25) == 20...25)
        #expect(missing.pictured(of: 12...15) == nil && missing.pictured(of: 10...20) == nil)
        #expect(missing.pictured(of: 8...25) == 8...10)
        #expect(MissingFiles(names: ["2"], start: 10).pictured(of: 12...900) == nil)
        // Too little before the stretch to show: what is after it, when that is enough, and else nothing.
        #expect(missing.pictured(of: 9.85...12) == 9.85...10 && missing.pictured(of: 9.95...12) == nil)
        #expect(missing.pictured(of: 9.95...25) == 20...25)
        #expect(missing.pictured(of: 12...20.15) == 20...20.15 && missing.pictured(of: 12...20.05) == nil)
        // A short one that is not cut is as it was asked for.
        #expect(missing.pictured(of: 9.95...10) == 9.95...10 && missing.pictured(of: 20...20.05) == 20...20.05)
        #expect(missing.contains(10) && !missing.contains(20) && !missing.contains(9.99))
    }

    @Test func aClipThatNothingPlacesSaysSo() {
        #expect(
            MissingPicture.notLinedUp.line(lap: "Lap 4") == "No picture of Lap 4: its clip is not lined up with it yet."
        )
        #expect(
            MissingPicture.notLinedUp.wordsInSheet
                == "The clip is not lined up with the session yet. Choose Line Up… beside it under Clips, in the "
                + "session's detail.")
    }

    /// In **Start/Finish and Sectors…** (#934). Two pairs mean the same to the driver there and read the same.
    @Test func everyReasonHasItsOwnWordsInTheSheet() {
        let alike: Set<MissingPicture> = [.couldNotLineUp, .lengthUnknown]
        let words = Self.all.filter { !alike.contains($0) }.map(\.wordsInSheet)
        #expect(Set(words).count == words.count)
        #expect(MissingPicture.couldNotLineUp.wordsInSheet == MissingPicture.notLinedUp.wordsInSheet)
        #expect(MissingPicture.lengthUnknown.wordsInSheet == MissingPicture.unreadable.wordsInSheet)
        #expect(words.allSatisfy { $0.hasSuffix(".") })
    }
}
