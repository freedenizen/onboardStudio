import Foundation
import Testing

@testable import ProjectModel

/// #933: how a video takes the Logbook's attribute mapping, which of its files are mapped in the video, and
/// what is asked before one saved with a mapping of its own follows. The columns and units are invented.
@Suite("A video follows the Logbook's attribute mapping (#933)")
struct VideoFollowsMappingTests {
    static let session = VideoMappingTests.session
    static let red = AttributeMappingTable([
        "speed": AttributeMapping(source: "wheel", sourceUnit: "km/h"), "brake": AttributeMapping(source: "b1"),
    ])

    static func entry(own: AttributeMappingTable = .init(), car: String = "Red") -> LogbookEntry {
        var entry = LogbookMappingsTests.entry("a", car: car, mapping: own)
        entry.id = session
        return entry
    }

    static func mappings(
        _ car: AttributeMappingTable = red, all: AttributeMappingTable = .init()
    ) -> LogbookMappings {
        LogbookMappings(allSessions: all, cars: [Car(name: "Red", attributeMappings: car)])
    }

    // MARK: - Taking it

    @Test func theCopyIsReplacedByWhatIsInForce() {
        let old = VideoMappingTests.data(AttributeMappingTable(["speed": AttributeMapping(source: "wheel")]))
        var project = Project(inputs: [old, VideoMappingTests.data(Self.red), VideoMappingTests.data(nil)])
        let before = project
        let changes = project.followMappings { $0 == Self.session ? Self.red : nil }
        #expect(changes == [MappingRefresh(input: old.id, roles: ["speed", "brake"])])
        #expect(project.inputs[0].dataSettings?.logbookMapping == Self.red)
        #expect(project.inputs[1] == before.inputs[1] && project.inputs[2] == before.inputs[2])
        #expect(project.followMappings { _ in Self.red }.isEmpty)
    }

    /// The session is not in this Logbook, or its cars cannot be read: the file keeps what it had.
    @Test func withoutTheSessionTheCopyStays() {
        var project = Project(inputs: [VideoMappingTests.data(Self.red)])
        let before = project
        #expect(project.followMappings { _ in nil }.isEmpty && project == before)
        // Taken out of the car's mapping, everything goes but not the following.
        _ = project.followMappings { _ in AttributeMappingTable() }
        #expect(project.inputs[0].dataSettings?.logbookMapping == AttributeMappingTable())
    }

    @Test func aGarageThatCannotBeReadIsNotAnEmptyOne() throws {
        let logbook = LogbookMappingsTests.scratch()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        #expect(logbook.carsIfReadable()?.isEmpty == true, "there is none yet")
        try logbook.saveCars([Car(name: "Red", attributeMappings: Self.red)])
        #expect(logbook.carsIfReadable()?.map(\.name) == ["Red"])
        try Data("[{".utf8).write(to: logbook.directory.appending(path: Logbook.garageFileName))
        #expect(logbook.carsIfReadable() == nil && logbook.cars().isEmpty)
        // A copy made with no cars would be another mapping: there is none to take.
        #expect(logbook.mappingsIfReadable(allSessions: Self.red) == nil)
    }

    // MARK: - Which are mapped in the video

    @Test func onlyFilesThatDoNotFollowAreMappedInTheVideo() {
        let (follower, own) = (VideoMappingTests.data(Self.red), VideoMappingTests.data(nil))
        let all = Project(inputs: [follower]).mappingLevels { _ in true }
        #expect(all.files.isEmpty && all.followers == [follower.id: Self.session] && !all.hasVideoLevel)
        // Its session is on another Mac: the copy is changed here, and no level of the video reaches it.
        let away = Project(inputs: [follower]).mappingLevels { _ in false }
        #expect(away.files == [follower.id] && away.followers.isEmpty && !away.hasVideoLevel)
        let mixed = Project(inputs: [follower, own]).mappingLevels { _ in true }
        #expect(mixed.files == [own.id] && mixed.hasVideoLevel)
        // Something set for the video is not left where nobody can see it.
        var rows = Project(inputs: [follower])
        rows.settings.attributeMappings = Self.red
        #expect(rows.mappingLevels { _ in true }.hasVideoLevel)
        #expect(Project().mappingLevels { _ in true } == VideoMappingLevels())
    }

    @Test func aFileJustAddedFollowsUnlessItIsMappedHere() {
        let (new, old) = (VideoMappingTests.data(nil), VideoMappingTests.data(nil))
        #expect(Project(inputs: [new]).takesMappingFromLogbook(new.id))
        #expect(Project(inputs: [old, new]).takesMappingFromLogbook(new.id))
        let mapped = VideoMappingTests.data(nil, own: Self.red)
        #expect(!Project(inputs: [mapped]).takesMappingFromLogbook(mapped.id))
    }

    /// What is set for this video is for every file of it: one added beside another, the only one there is — an
    /// old video's file taken out and added again — and one added to a template that brought it.
    @Test func aFileAddedReadsWhatIsSetForTheVideo() throws {
        let new = VideoMappingTests.data(nil)
        for others in [[], [VideoMappingTests.data(nil)], [VideoMappingTests.data(Self.red)]] {
            var project = Project(inputs: others + [new])
            #expect(project.newDataFollowsLogbook && project.takesMappingFromLogbook(new.id))
            project.settings.attributeMappings = Self.red
            #expect(!project.newDataFollowsLogbook && !project.takesMappingFromLogbook(new.id))
            // Nor when an Undo brings back what was set after the file was entered.
            project.link(new.id, to: .init(entryID: Self.session, mapping: AttributeMappingTable()))
            let settings = try #require(project.input(new.id)?.dataSettings)
            #expect(settings.logbookEntryID == Self.session && settings.logbookMapping == nil)
            #expect(project.mappingResolver(for: settings, allSessions: .init()).folded == Self.red)
            #expect(settings.canFollowMapping(isArchive: false), "it is offered instead")
        }
        var template = ProjectTemplate(name: "t", project: Project())
        template.settings.attributeMappings = Self.red
        #expect(!template.makeProject().newDataFollowsLogbook)
    }

    /// Opened with the Logbook as it was, a video is not marked edited; with another mapping it is, unless the
    /// file was added since the last save.
    @Test func onlyAChangeMarksTheVideoEdited() {
        var project = Project(inputs: [VideoMappingTests.data(Self.red), VideoMappingTests.data(.init())])
        let ids = project.inputs.map(\.id)
        let before = project
        let none = project.followMappings { _ in nil }
        #expect(!none.marksEdited(added: []) && project == before)
        let changes = project.followMappings { _ in Self.red }
        #expect(changes.map(\.input) == [ids[1]])
        #expect(changes.marksEdited(added: []) && changes.marksEdited(added: [ids[0]]))
        #expect(!changes.marksEdited(added: [ids[1]]))
        #expect(!project.followMappings { _ in Self.red }.marksEdited(added: []))
    }

    @Test func whatAnOldVersionSetByColumnKeepsAFileFromFollowing() {
        var settings = DataInputSettings()
        #expect(settings.canFollowMapping(isArchive: true))
        settings.legacyNumberedChannels = true
        #expect(!settings.canFollowMapping(isArchive: true) && settings.canFollowMapping(isArchive: false))
        settings.unitOverrides = ["wheel": "mph"]
        #expect(!settings.canFollowMapping(isArchive: false))
        settings = DataInputSettings()
        settings.logbookMapping = AttributeMappingTable()
        #expect(!settings.canFollowMapping(isArchive: false), "it does already")
    }

    // MARK: - The question

    @Test func theSameMappingIsNotAskedAbout() {
        let split = AttributeMappingTable(["speed": AttributeMapping(source: "wheel", sourceUnit: "km/h")])
        let entry = Self.entry(own: AttributeMappingTable(["brake": Self.red["brake"]]))
        #expect(Self.mappings(split).questionToFollow(Self.red, entry: entry) == nil)
        // Said two ways, that a column is not turned round is the same.
        var straight = Self.red
        straight["brake"].reversed = false
        #expect(Self.mappings().questionToFollow(straight, entry: Self.entry()) == nil)
    }

    /// Whatever the session is given to keep, it then reads as the video did.
    @Test func whatIsKeptReadsTheSameInTheLogbook() throws {
        let turned = AttributeMappingTable([
            "lateralG": AttributeMapping(source: "x", reversed: true), "speed": AttributeMapping(displayUnit: "mph"),
        ])
        let videos: [AttributeMappingTable] = [
            // Another unit, another column, one more attribute, a car's reversal undone.
            AttributeMappingTable([
                "speed": AttributeMapping(source: "gps", sourceUnit: "mph", displayUnit: "mph"),
                "lateralG": AttributeMapping(source: "x"),
            ]),
            AttributeMappingTable([
                "speed": AttributeMapping(displayUnit: "km/h"),
                "lateralG": AttributeMapping(source: "y", reversed: true),
                "absActive": AttributeMapping(source: "abs", threshold: 3),
            ]),
        ]
        for video in videos {
            let mappings = Self.mappings(turned)
            var entry = Self.entry(own: AttributeMappingTable(["speed": AttributeMapping(source: "old")]))
            let question = try #require(mappings.questionToFollow(video, entry: entry))
            entry.ownMapping = try #require(question.own)
            #expect(mappings.inForce(for: entry).roles(differingFrom: video).isEmpty)
            #expect(mappings.questionToFollow(video, entry: entry) == nil)
        }
        // No more than the difference is written: the rest goes on following the car.
        let question = try #require(
            Self.mappings().questionToFollow(
                AttributeMappingTable([
                    "speed": AttributeMapping(source: "wheel", sourceUnit: "mph"), "brake": Self.red["brake"],
                ]), entry: Self.entry()))
        #expect(question.roles == ["speed"])
        #expect(question.own == AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "mph")]))
    }

    /// The car sets a column where the video leaves it to the data: nothing the session could say undoes that.
    @Test func aSessionCannotKeepWhatItsCarForbids() throws {
        let question = try #require(Self.mappings().questionToFollow(AttributeMappingTable(), entry: Self.entry()))
        #expect(question.roles == ["speed", "brake"] && question.own == nil)
        let words = MappingWording.words(question, file: "log", session: "Stadium")
        #expect(words.contains("Speed and Brake differently for “log”"))
        #expect(words.contains("cannot take") && !words.contains("Keeping"))
        // The session's own row is another matter: that one is taken away.
        let own = try #require(Self.mappings(.init()).questionToFollow(.init(), entry: Self.entry(own: Self.red)))
        #expect(own.own == AttributeMappingTable())
        #expect(MappingWording.words(own, file: "log", session: "Stadium").contains("Keeping this video's mapping"))
    }

    @Test func followingTakesTheFilesOwnMappingAway() throws {
        var project = Project(inputs: [VideoMappingTests.data(nil, own: Self.red)])
        project.settings.attributeMappings = Self.red
        project.followMapping(project.inputs[0].id, copy: AttributeMappingTable())
        let settings = try #require(project.inputs[0].dataSettings)
        #expect(settings.logbookMapping == AttributeMappingTable() && settings.attributeMappings.isEmpty)
        #expect(project.mappingResolver(for: settings, allSessions: Self.red).folded.isEmpty)
        #expect(project.settings.attributeMappings == Self.red, "other files may read it")
    }

    @Test func aLongListIsCounted() {
        #expect(MappingWording.followed(["speed"]).hasSuffix("changed for Speed."))
        let many: Set = ["speed", "rpm", "gear", "throttle", "brake", "clutch", "canbus:x"]
        #expect(MappingWording.followed(many).contains("Speed, RPM, Gear, Throttle, and 3 more"))
    }
}
