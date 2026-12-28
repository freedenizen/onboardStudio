import Foundation
import Testing

@testable import ProjectModel

/// Who may save, import and go back from a video, and set anything of its own (#934).
@Suite("What a video may do to its circuit (#934)")
struct VideoCircuitRightsTests {
    private static func rights(_ laps: VideoCircuitRights.Laps, _ knows: Bool) -> VideoCircuitRights {
        .init(laps: laps, knowsCircuit: knows)
    }

    @Test(arguments: [true, false])
    func aFileWithLapsOfItsOwnMayDoAllThatItsPlaceAllows(knows: Bool) {
        let rights = Self.rights(.own, knows)
        #expect(rights.canSetHere && rights.canSave == knows && rights.canReset == knows)
        #expect(rights.importing == .circuitToo)
        #expect(rights.allows(.save) == knows && rights.allows(.reset) == knows && rights.allows(.importFile))
    }

    @Test func aFileThatHasItsSessionsLapsMayDoNothing() {
        for knows in [true, false] {
            let rights = Self.rights(.session, knows)
            #expect(!rights.canSetHere && rights.importing == nil)
            #expect(VideoCircuitRights.Action.allCases.allSatisfy { !rights.allows($0) })
        }
    }

    /// What was set in it would be lost once something times its session, so it can be saved; the card has the rest.
    @Test func aFileWhoseSessionNothingTimesYetMaySave() {
        let there = Self.rights(.untimedSession, true)
        #expect(there.canSetHere && there.canSave && !there.canReset && there.importing == nil)
        let nowhere = Self.rights(.untimedSession, false)
        #expect(nowhere.canSetHere && !nowhere.canSave && !nowhere.canReset && nowhere.importing == .videoOnly)
        #expect(!nowhere.allows(.importFile), "the circuit is given nothing")
    }

    @Test func itGoesByTheFileAndItsSession() {
        var entry = LogbookEntry(file: .init(path: "/a", contentHash: "a", byteCount: 1, importerID: "racechrono-csv"))
        var settings = DataInputSettings()
        func laps(_ session: LogbookEntry?) -> VideoCircuitRights.Laps {
            VideoCircuitRights(of: settings, session: session, knowsCircuit: true).laps
        }
        #expect(laps(entry) == .own)
        settings.followsLogbookLaps = true
        // Taken out of the Logbook, the session has nothing to follow.
        #expect(laps(nil) == .own && laps(entry) == .untimedSession)
        entry.lapTiming = .file(sectors: SectorSpec())
        #expect(laps(entry) == .session, "it began to follow while a question was up")
        settings.followsLogbookLaps = false
        #expect(laps(entry) == .own)
    }

    @Test func theBarSaysWhatAVideoDid() {
        var activity = CircuitTimingActivity(.line, title: "Test", total: 0)
        activity.isReading = false
        #expect(!activity.hasSummary)
        activity.origin = .init(words: "Saved the turn names for Test from a video.")
        #expect(activity.hasSummary && activity.summary == "Saved the turn names for Test from a video.")
        (activity.total, activity.done) = (2, 2)
        #expect(
            activity.summary == "Saved the turn names for Test from a video. 2 sessions timed again."
                && activity.result == "2 sessions timed again.")
    }
}
