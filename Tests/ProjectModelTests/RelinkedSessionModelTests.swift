import Foundation
import Testing

@testable import ProjectModel

/// #993: what becomes of a data input when the file chosen for it is, or is not, its session's. Which it is, is
/// `RelinkedSessionTests`'s.
@Suite("The session of a relinked data file (#993)")
struct RelinkedSessionModelTests {
    static let (old, new) = (UUID(), UUID())

    /// A file that has everything from its session, lined up by hand.
    static func input(copy: AttributeMappingTable? = AttributeMappingTable()) -> Input {
        var settings = DataInputSettings()
        (settings.logbookEntryID, settings.logbookMapping) = (old, copy)
        (settings.followsLogbookLaps, settings.followsLogbookProcessing) = (true, true)
        settings.lapLine = LapLineSpec(latitude: 45, longitude: -122)
        var input = Input(label: "log", source: MediaReference(path: "/a/log.csv"), kind: .data(settings))
        input.sync = SyncSettings(offsetInProject: 12.5)
        return input
    }

    /// As the editor does it.
    private func relinked(_ input: Input, _ session: RelinkedSession, isTimed: Bool = true) -> Input {
        var input = input
        _ = input.relinkMapping(session.match, inForce: AttributeMappingTable())
        _ = input.relinkProcessing(session.match, inForce: DataProcessing())
        _ = input.relinkLineUp(session.match)
        input.relinkSession(session, isTimed: isTimed)
        return input
    }

    @Test func theSameDriveGoesOnWithItsSession() {
        let input = Self.input()
        for match in [FileContents.Match.session, .asBefore] {
            #expect(relinked(input, .same(match)) == input)
        }
        let export = relinked(Self.input(), .same(.other))
        #expect(export.dataSettings?.logbookEntryID == Self.old)
        #expect(export.dataSettings?.hasLeftItsSession == false)
        #expect(export.sync == Self.input().sync)
    }

    @Test func aDriveTheLogbookDoesNotHaveLeavesTheSession() throws {
        // Nor one that nothing shows the drive of.
        #expect(relinked(Self.input(), .unknown).kind == relinked(Self.input(), .none).kind)
        for copy in [AttributeMappingTable(), nil] {
            let input = relinked(Self.input(copy: copy), .none)
            let settings = try #require(input.dataSettings)
            #expect(settings.settingsSessionID == nil && settings.hasLeftItsSession)
            #expect(!settings.followsLogbookMapping && !settings.followsLogbookLaps && !settings.takesLogbookProcessing)
            // It is read as it was, and lies where it lay.
            #expect(settings.logbookMapping == copy && settings.lapLine == Self.input().dataSettings?.lapLine)
            #expect(input.sync == Self.input().sync)
            // Saved, and opened again.
            let saved = try Project.decode(try Project(inputs: [input]).encoded())
            #expect(saved.inputs[0].dataSettings == settings)
            // Its session's file again: as it was.
            #expect(relinked(input, .another(Self.old)).dataSettings?.logbookEntryID == Self.old)
            #expect(relinked(input, .another(Self.old)).dataSettings?.mappingDetached == false)
        }
    }

    @Test func aDriveTheLogbookHasGoesWithItsSession() throws {
        let input = relinked(Self.input(), .another(Self.new))
        let settings = try #require(input.dataSettings)
        #expect(settings.logbookEntryID == Self.new && input.sync == Self.input().sync)
        #expect(settings.followsLogbookMapping && settings.followsLogbookLaps && settings.takesLogbookProcessing)
        // Nothing times that session: the lines here are of another drive, and are not to be written there.
        let untimed = try #require(relinked(Self.input(), .another(Self.new), isTimed: false).dataSettings)
        #expect(untimed.logbookEntryID == Self.new && !untimed.followsLogbookLaps)

        // Another export of it has other columns, and may have other laps.
        let export = try #require(relinked(Self.input(), .anotherAsExport(Self.new)).dataSettings)
        #expect(export.logbookEntryID == Self.new && export.mappingDetached && !export.followsLogbookLaps)
        #expect(!export.hasLeftItsSession)
        let logger = try #require(relinked(Self.input(), .otherLogger(of: Self.new)).dataSettings)
        #expect(logger.isOtherLogger && logger.joinedLogbookEntryID == Self.new && !logger.hasLeftItsSession)
    }

    @Test func itIsSaid() {
        #expect(RelinkedSessionWording.relinked("log", .same(.other), title: "Invented") == nil)
        let another = RelinkedSessionWording.relinked("log", .another(Self.new), title: "Invented")
        #expect(another?.hasSuffix(": Invented.") == true)
        #expect(RelinkedSessionWording.relinked("log", .none, title: nil)?.contains("does not have") == true)
        // That it is another drive is said only where that was found.
        let unknown = RelinkedSessionWording.relinked("log", .unknown, title: nil)
        #expect(unknown?.contains("another drive") == false && unknown?.contains("no session") == true)
        #expect(!RelinkedSessionWording.noSession.contains("another drive"))
        #expect(RelinkedSessionWording.noSession.contains("Add Files to Logbook…"))
    }
}
