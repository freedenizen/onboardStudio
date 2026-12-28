import Foundation
import Testing

@testable import ProjectModel

/// #895: a chosen lap of a Logbook session with no picture says why, under the picture or where it
/// would be.
@Suite("Why a lap has no picture (#895)")
struct MissingPictureTests {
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
        #expect(Set(MissingPicture.allCases.map { $0.line(lap: "L") }).count == MissingPicture.allCases.count)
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
        let words = MissingPicture.allCases.filter { !alike.contains($0) }.map(\.wordsInSheet)
        #expect(Set(words).count == words.count)
        #expect(MissingPicture.couldNotLineUp.wordsInSheet == MissingPicture.notLinedUp.wordsInSheet)
        #expect(MissingPicture.lengthUnknown.wordsInSheet == MissingPicture.unreadable.wordsInSheet)
        #expect(words.allSatisfy { $0.hasSuffix(".") })
    }
}
