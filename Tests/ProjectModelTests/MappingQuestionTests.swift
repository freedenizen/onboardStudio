import Foundation
import Testing

@testable import ProjectModel

/// #933: what the two answers to Follow the Logbook's Mapping… write, and what is said of them first. And a
/// file that is not the session's, by relinking or by its bytes. The columns and units are invented.
@Suite("Which mapping to keep, and of which file (#933)")
struct MappingQuestionTests {
    typealias Follows = VideoFollowsMappingTests
    static let video = AttributeMappingTable([
        "speed": AttributeMapping(source: "gps", sourceUnit: "mph"), "brake": AttributeMapping(source: "b1"),
    ])

    /// A Logbook with two sessions in one car, the first with settings of its own.
    static func logbook() throws -> (Logbook, [LogbookEntry]) {
        let logbook = LogbookMappingsTests.scratch("question")
        let own = AttributeMappingTable([
            "speed": AttributeMapping(sourceUnit: "ft/s"), "gear": AttributeMapping(source: "g"),
        ])
        let (first, second) = (Follows.entry(own: own), LogbookMappingsTests.entry("b", car: "Red"))
        try logbook.saveCars([Car(name: "Red", attributeMappings: Follows.red)])
        try logbook.save(first)
        try logbook.save(second)
        return (logbook, [first, second])
    }

    /// Keep: the session is read as the video was, its car and the car's other session as they were.
    @Test func keepingWritesTheSessionAndNothingElse() throws {
        let (logbook, sessions) = try Self.logbook()
        let (first, second) = (sessions[0], sessions[1])
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let cars = logbook.cars()
        var here = Self.video
        here["gear"].source = "g"
        let before = logbook.mappings(allSessions: .init())
        let question = try #require(before.questionToFollow(here, entry: first))
        #expect(question.roles == ["speed"] && question.replaced == ["speed"] && question.canKeep)
        let edit = try #require(question.keeping(on: first.id))
        #expect(edit.place == .session(first.id) && Set(edit.rows.keys) == ["speed"])
        try logbook.changeMappings([edit])

        let now = try #require(logbook.entry(id: first.id))
        let after = logbook.mappings(allSessions: .init())
        #expect(now.ownMapping["gear"] == AttributeMapping(source: "g"))
        #expect(after.questionToFollow(here, entry: now) == nil)
        #expect(logbook.cars() == cars)
        let other = try #require(logbook.entry(id: second.id))
        #expect(other.ownMapping.isEmpty && after.inForce(for: other) == before.inForce(for: second))
        // The video follows and is read as it was; without its own mapping it goes on so.
        var project = Project(inputs: [VideoMappingTests.data(nil, own: here)])
        project.followMapping(project.inputs[0].id, copy: after.inForce(for: now))
        let settings = try #require(project.inputs[0].dataSettings)
        #expect(project.mappingResolver(for: settings, allSessions: .init()).folded.roles(differingFrom: here).isEmpty)
        #expect(project.followMappings { _ in after.inForce(for: now) }.isEmpty)
    }

    /// The Attributes window can be used while the question is up: the answer was to another one then.
    @Test func aRowGivenMeanwhileIsAnotherQuestion() throws {
        let (logbook, sessions) = try Self.logbook()
        let first = sessions[0]
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let asked = try #require(logbook.mappings(allSessions: .init()).questionToFollow(Self.video, entry: first))
        let rpm = AttributeMapping(source: "tach")
        try logbook.changeMappings([.init(at: .session(first.id), rows: ["rpm": rpm])])
        let now = try #require(logbook.entry(id: first.id))
        let fresh = try #require(logbook.mappings(allSessions: .init()).questionToFollow(Self.video, entry: now))
        #expect(fresh != asked && fresh.replaced == asked.replaced.union(["rpm"]))
        // What the first would have written says nothing of the new row.
        #expect(asked.keeping(on: first.id)?.rows["rpm"] == nil)
    }

    @Test func whatIsReplacedIsSaid() throws {
        let entry = Follows.entry(own: AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "ft/s")]))
        let mappings = Follows.mappings()
        let question = try #require(mappings.questionToFollow(Self.video, entry: entry))
        let words = MappingWording.words(question, file: "log", session: "Stadium")
        #expect(words.contains("replaces what is set for the session itself for Speed."))
        #expect(words.contains("every other video that follows the session"))
        let free = try #require(mappings.questionToFollow(Self.video, entry: Follows.entry()))
        #expect(free.replaced.isEmpty)
        #expect(!MappingWording.words(free, file: "log", session: "Stadium").contains("replaces"))
        let kept = MappingWording.kept(question, file: "log", session: "Stadium")
        #expect(
            kept.contains("Speed") && kept.contains("Session ▸ Map Attributes…") && kept.contains("before you quit"))
    }

    /// The file is read the same, and a lap the video draws from another session is not.
    @Test func aLapOfAnotherSessionIsAskedAbout() throws {
        let entry = Follows.entry()
        let (here, laps) = (Follows.red, Set([UUID()]))
        #expect(Follows.mappings().questionToFollow(here, entry: entry) == nil)
        let question = try #require(Follows.mappings().questionToFollow(here, entry: entry, laps: laps))
        #expect(question.roles.isEmpty && !question.canKeep && question.keeping(on: entry.id) == nil)
        let words = MappingWording.words(question, file: "log", session: "Stadium", laps: ["Sunday"])
        #expect(words.contains("read and shown the same") && words.contains("The lap this video draws from Sunday"))
        #expect(!words.contains("Keeping"))
        let both = try #require(Follows.mappings().questionToFollow(Self.video, entry: entry, laps: laps))
        #expect(both.canKeep)
        #expect(
            MappingWording.words(both, file: "log", session: "Stadium", laps: ["Sunday"])
                .contains("Either way, the lap this video draws from Sunday"))
    }

    // MARK: - Another file

    /// Relinked to another file, it is read as it was, and what its old session's car is given is not for it.
    @Test func relinkedToAnotherFileItKeepsTheMappingAsItsOwn() throws {
        var project = Project(inputs: [VideoMappingTests.data(Follows.red), VideoMappingTests.data(nil)])
        let plain = project.inputs[1]
        for index in project.inputs.indices { project.inputs[index].stopFollowingMapping() }
        let settings = try #require(project.inputs[0].dataSettings)
        #expect(settings.logbookMapping == nil && settings.attributeMappings == Follows.red)
        #expect(project.mappingResolver(for: settings, allSessions: .init()).folded == Follows.red)
        #expect(project.inputs[1] == plain)
        #expect(project.followMappings { _ in Self.video }.isEmpty)
        #expect(project.mappingLevels { _ in true }.files.count == 2)
    }

    @Test func aSessionsFileIsToldByItsBytes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "contents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String, _ text: String) throws -> URL {
            let url = folder.appending(path: name)
            try Data(text.utf8).write(to: url)
            return url
        }
        let (log, copy) = (try write("log.csv", "time,a"), try write("copy.csv", "time,a"))
        let (sameLength, longer) = (try write("other.csv", "time,b"), try write("longer.csv", "time,a,b"))
        let hash = try LogbookEntry.hash(of: log)
        let known = LogbookEntry.SourceFile(
            path: log.path, contentHash: hash.hex, byteCount: hash.byteCount, importerID: "x")

        var contents = FileContents()
        for (url, answer) in [(copy, FileContents.Answer.same), (sameLength, .other)] {
            let stamp = try #require(FileContents.Stamp(of: url))
            #expect(contents.compare(stamp, with: known) == .unread)
            #expect(contents.compare(stamp, with: known) == .reading, "read once")
            contents.note(try LogbookEntry.hash(of: url).hex, of: stamp)
            #expect(contents.compare(stamp, with: known) == answer)
        }
        #expect(contents.compare(try #require(FileContents.Stamp(of: longer)), with: known) == .other)
        // Written again, it is another file.
        let stamp = try #require(FileContents.Stamp(of: copy))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: copy.path)
        let again = try #require(FileContents.Stamp(of: URL(fileURLWithPath: copy.path)))
        #expect(again != stamp && contents.compare(again, with: known) == .unread)

        // Relinking: by the session, else by the file there was, else by the name.
        let gone = folder.appending(path: "gone/copy.csv")
        #expect(FileContents.isSame(copy, session: known, old: gone))
        #expect(!FileContents.isSame(sameLength, session: known, old: gone))
        #expect(FileContents.isSame(copy, session: nil, old: log))
        #expect(!FileContents.isSame(sameLength, session: nil, old: log))
        #expect(
            FileContents.isSame(copy, session: nil, old: gone) && !FileContents.isSame(log, session: nil, old: gone))
    }
}
