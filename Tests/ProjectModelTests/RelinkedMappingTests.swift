import Foundation
import Testing

@testable import ProjectModel

/// #933: a data file that follows the Logbook's mapping, relinked: to another file, and back to its session's.
/// The columns and units are invented.
@Suite("The mapping of a relinked data file (#933)")
struct RelinkedMappingTests {
    typealias Follows = VideoFollowsMappingTests
    static let roles = ["speed", "brake", "gear", "lateralG"]
    /// Set for the video and for all sessions: every field, for every attribute.
    static let everything = AttributeMappingTable(
        Dictionary(
            uniqueKeysWithValues: roles.map {
                (
                    $0,
                    AttributeMapping(
                        source: "other", sourceUnit: "km/h", displayUnit: "mph", threshold: 3, reversed: true)
                )
            }))
    static let partial = AttributeMappingTable([
        "speed": AttributeMapping(source: "gps"), "brake": AttributeMapping(displayUnit: "bar"),
    ])

    private static func resolved(_ input: Input, in project: Project) throws -> [AttributeMapping] {
        let settings = try #require(input.dataSettings)
        let folded = project.mappingResolver(for: settings, allSessions: everything).folded
        return roles.map { folded[$0] }
    }

    // MARK: - To another file

    /// It is read as it was, field by field: neither what is set for the video nor for all sessions fills what
    /// the copy leaves open. The Logbook replaces the copy no more, and it is changed in the video.
    @Test func anotherFileIsReadAsTheFirstWas() throws {
        for copy in [Self.partial, AttributeMappingTable()] {
            var project = Project(inputs: [VideoMappingTests.data(copy), VideoMappingTests.data(nil)])
            project.settings.attributeMappings = Self.everything
            let (before, plain) = (try Self.resolved(project.inputs[0], in: project), project.inputs[1])
            #expect(project.inputs[0].relinkMapping(.other, inForce: Follows.red) == .stopped)
            #expect(project.inputs[1].relinkMapping(.other, inForce: Follows.red) == .unchanged)
            let after = try Self.resolved(project.inputs[0], in: project)
            for (one, other) in zip(before, after) {
                #expect(one.source == other.source && one.sourceUnit == other.sourceUnit)
                #expect(one.reversed == other.reversed && one.displayUnit == other.displayUnit)
                #expect(one.threshold == other.threshold)
            }
            #expect(before == Self.roles.map { copy[$0] }, "the copy is all that is read")
            #expect(project.inputs[1] == plain)

            let settings = try #require(project.inputs[0].dataSettings)
            #expect(settings.logbookMapping == copy && settings.logbookEntryID == VideoMappingTests.session)
            #expect(settings.attributeMappings.isEmpty && !settings.followsLogbookMapping)
            #expect(project.followMappings { _ in Follows.red }.isEmpty)
            let levels = project.mappingLevels { _ in true }
            #expect(levels.files.contains(project.inputs[0].id) && levels.followers.isEmpty)
            // Again to another, and saved: the same.
            #expect(project.inputs[0].relinkMapping(.other, inForce: copy) == .unchanged)
            #expect(try Project.decode(try project.encoded()).inputs[0].dataSettings == settings)
        }
        #expect(MappingWording.relinked("log", .stopped)?.contains("Map Attributes…") == true)
        #expect(MappingWording.relinked("log", .unchanged) == nil)
    }

    /// The video's clips are lined up by the Logbook, and the data goes with them after as before: it is only
    /// the mapping that stops following.
    @Test func theDataStillMovesWithTheSessionsClips() throws {
        var project = SeatingTests.seated()
        let index = try #require(project.inputs.firstIndex { $0.dataSettings != nil })
        project.followMapping(project.inputs[index].id, copy: Self.partial)
        #expect(project.inputs[index].relinkMapping(.other, inForce: nil) == .stopped)
        SeatingTests.expectInStep(project)
        let id = project.inputs[index].id
        #expect(project.takesSyncFromLogbook(id) && project.followsLogbook(id))
        #expect(project.data(following: SeatingTests.session).map(\.id) == [id])

        let (was, moved) = (project.inputs[index].sync, [SeatingTests.front: 90.0, SeatingTests.rear: 107.5])
        project.follow(SeatingTests.session, lineUps: moved)
        #expect(project.inputs[index].sync != was, "the Logbook's line-up moved the clips alone")
        SeatingTests.expectInStep(project, lineUps: moved)
        #expect(project.inputs[index].dataSettings?.logbookMapping == Self.partial)
    }

    /// Every file saved before has no word of it, and one with a copy follows, as it did.
    @Test func aFileWithoutTheFieldFollows() throws {
        var project = Project(inputs: [VideoMappingTests.data(Self.partial)])
        let root = try VideoMappingTests.root(project)
        var text = try #require(String(data: try JSONSerialization.data(withJSONObject: root), encoding: .utf8))
        #expect(text.contains("\"mappingDetached\":false"))
        text = text.replacingOccurrences(of: "\"mappingDetached\":false,", with: "")
            .replacingOccurrences(of: ",\"mappingDetached\":false", with: "")
        #expect(!text.contains("mappingDetached"))
        project = try Project.decode(Data(text.utf8))
        #expect(project.inputs[0].dataSettings?.followsLogbookMapping == true)
        #expect(project.followMappings { _ in Follows.red }.count == 1)
    }

    // MARK: - Back to the session's

    /// The driver chose the wrong file and then the right one: it follows again, and later changes reach it.
    @Test func backAtItsOwnFileItFollowsAgain() throws {
        var project = Project(inputs: [VideoMappingTests.data(Self.partial)])
        _ = project.inputs[0].relinkMapping(.other, inForce: Self.partial)
        // The wrong file from another place is still the wrong one.
        #expect(project.inputs[0].relinkMapping(.asBefore, inForce: Self.partial) == .unchanged)
        #expect(project.inputs[0].dataSettings?.followsLogbookMapping == false)
        #expect(project.inputs[0].relinkMapping(.session, inForce: Self.partial) == .followsAgain)
        #expect(project.inputs[0].dataSettings?.followsLogbookMapping == true)
        #expect(project.followMappings { _ in Self.partial }.isEmpty)
        #expect(project.followMappings { _ in Follows.red }.count == 1)
        #expect(MappingWording.relinked("log", .followsAgain)?.contains("follows") == true)
    }

    /// Mapped in the video meanwhile, or in the Logbook, or with the cars unreadable: nothing is replaced, and
    /// following is offered with its question.
    @Test func whatWouldChangeIsOfferedAndNotDone() throws {
        for (edited, inForce) in [
            (Follows.red, Self.partial), (Self.partial, Follows.red), (Self.partial, nil as AttributeMappingTable?),
        ] {
            var project = Project(inputs: [VideoMappingTests.data(Self.partial)])
            _ = project.inputs[0].relinkMapping(.other, inForce: Self.partial)
            project.inputs[0].changeDataSettings { $0.logbookMapping = edited }
            let before = project
            #expect(project.inputs[0].relinkMapping(.session, inForce: inForce) == .couldFollow)
            #expect(project == before)
            #expect(project.followMappings { _ in inForce }.isEmpty)
            let settings = try #require(project.inputs[0].dataSettings)
            #expect(settings.canFollowMapping(isArchive: false))
            // Taken up, it follows.
            project.followMapping(project.inputs[0].id, copy: Self.partial)
            #expect(project.inputs[0].dataSettings?.followsLogbookMapping == true)
        }
        let kept = try #require(Follows.mappings().questionToFollow(Self.partial, entry: Follows.entry()))
        #expect(!kept.roles.isEmpty, "the copy is what the question is about")
        #expect(MappingWording.relinked("log", .couldFollow)?.contains("Follow the Logbook's Mapping…") == true)
    }

    // MARK: - Which file it is

    /// Told by the bytes, and by reading no more files than there is doubt about.
    @Test func whatAChosenFileIs() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "relinked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ name: String, _ text: String) throws -> URL {
            let url = folder.appending(path: name)
            try Data(text.utf8).write(to: url)
            return url
        }
        let (log, copy) = (try write("log.csv", "time,a"), try write("copy.csv", "time,a"))
        let (other, longer) = (try write("other.csv", "time,b"), try write("longer.csv", "time,a,b"))
        let otherCopy = try write("moved.csv", "time,b")
        let gone = folder.appending(path: "gone/copy.csv")
        let hash = try LogbookEntry.hash(of: log)
        let session = LogbookEntry.SourceFile(
            path: log.path, contentHash: hash.hex, byteCount: hash.byteCount, importerID: "x")

        /// The match, and the files read for it.
        func match(_ new: URL, _ session: LogbookEntry.SourceFile?, old: URL) -> (FileContents.Match, [String]) {
            var read: [String] = []
            let match = FileContents.match(new, session: session, old: old) {
                read.append($0.lastPathComponent)
                return try LogbookEntry.hash(of: $0).hex
            }
            return (match, read)
        }
        #expect(match(copy, session, old: gone) == (.session, ["copy.csv"]))
        #expect(match(other, session, old: gone) == (.other, ["other.csv"]))
        // Of another length than either, none is read.
        #expect(match(longer, session, old: log) == (.other, []))
        #expect(match(longer, nil, old: log) == (.other, []))
        // The file it was, elsewhere, though the session's was written since.
        #expect(match(otherCopy, session, old: other).0 == .asBefore)
        // With no session here: by the file it was, else by its name.
        #expect(match(copy, nil, old: log).0 == .asBefore && match(other, nil, old: log).0 == .other)
        #expect(match(copy, nil, old: gone) == (.asBefore, []) && match(log, nil, old: gone) == (.other, []))
        #expect(match(gone, session, old: log) == (.other, []), "a file that is not there")
    }

    // MARK: - What waits for the video to be read

    /// One answer for each file, the last given, and none lost to another file's.
    @Test func everyFilesAnswerWaits() {
        let (first, second) = (InputID(), InputID())
        var waiting = AwaitedAnswers<String>()
        waiting.wait("ask", for: first)
        waiting.wait("ask", for: second)
        waiting.wait("keep", for: first)
        var done: [String] = []
        while let next = waiting.next() {
            done.append((next.file == first ? "1 " : "2 ") + next.answer)
            // Taking one up starts another compile, for which the next has to wait again.
            if done.count == 1, let after = waiting.next() { waiting.wait(after.answer, for: after.file) }
        }
        #expect(done == ["1 keep", "2 ask"])
        #expect(MappingWording.askAgain.contains("nothing was done"))
    }

    /// An answer goes with its file, without a word, and with its offer, of which the driver is told.
    @Test func anAnswerGoesWithItsFileOrItsOffer() {
        var project = Project(inputs: [VideoMappingTests.data(nil), VideoMappingTests.data(nil)])
        let ids = project.inputs.map(\.id)
        var waiting = AwaitedAnswers<String>()
        for id in ids { waiting.wait("ask", for: id) }
        let all = waiting
        var isToSay = waiting.dropUnoffered(in: project, offered: Set(ids))
        #expect(!isToSay && !waiting.isEmpty, "both are due")

        // Its offer has gone, and the other is still to be asked.
        isToSay = waiting.dropUnoffered(in: project, offered: [ids[1]])
        #expect(isToSay)
        #expect(waiting.next()?.file == ids[1] && waiting.isEmpty)

        // Removed, whether or not the offers have been looked up since.
        project.inputs.removeFirst()
        for offered in [Set(ids), [ids[1]]] {
            waiting = all
            isToSay = waiting.dropUnoffered(in: project, offered: offered)
            #expect(!isToSay, "there is no file to speak of")
            #expect(waiting.next()?.file == ids[1] && waiting.isEmpty)
        }
    }

    /// A session's file added to a video with something set for it is named, whether the Logbook entered it
    /// or handed it over with entering switched off: what says so is the session in the file's settings.
    @Test func filesThatPassOverTheLogbookAreNamedOnce() {
        var project = Project(inputs: [
            VideoMappingTests.data(nil), VideoMappingTests.data(Follows.red), SeatingTests.data(entry: nil),
        ])
        project.settings.attributeMappings = Self.partial
        var files = PassedOverFiles()
        #expect(files.line(after: "Bound.", isUnreadable: false) == nil)
        for input in project.inputs { files.note(input.id, in: project, isArchive: false) }
        let words = MappingWording.passesOver(["data"])
        #expect(files.line(after: "Bound.", isUnreadable: false) == "Bound. " + words)
        #expect(files.line(after: "Bound.", isUnreadable: false) == nil, "said once")
        files.note(project.inputs[0].id, in: project, isArchive: false)
        #expect(files.line(after: nil, isUnreadable: true) == MappingWording.passesOver(["data"], isUnreadable: true))
    }
}
