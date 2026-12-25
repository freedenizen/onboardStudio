import Foundation
import Importers
import ProjectModel
import RenderKit
import TelemetryKit
import Testing

@testable import MediaKit

/// A video whose data follows the Logbook's attribute mapping, through the files (#933): what it reads
/// itself, what it draws of other sessions, and when it reads either again. The fixture's speed column is
/// miles an hour; the mappings here say otherwise, as nobody's would.
@Suite("A video reads its data through its copy of the Logbook's mapping (#933)", .serialized)
struct VideoMappingReadingTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "following-\(UUID().uuidString)")
    var logbook: Logbook { Logbook(directory: directory.appending(path: "Logbook")) }
    var location: ProjectLocation { ProjectLocation(directory.appending(path: "x.onboardproj")) }

    static let speed = ChannelRole.speed.identifier
    static let metres = AttributeMappingTable([speed: AttributeMapping(sourceUnit: "m/s")])
    static let kilometres = AttributeMappingTable([speed: AttributeMapping(sourceUnit: "km/h")])
    static let mph = 0.44704
    static let none = AttributeMappingTable()

    /// A session of the Logbook, its best lap `slower` seconds off the fixture's.
    func session(_ name: String, car: String, slower: Double = 0) throws -> LogbookEntry {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        // Its own bytes, so each copy is a session.
        try (Data(contentsOf: CornerExportsTests.fixture) + Data("# \(name)\n".utf8)).write(to: url)
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: url), file: url, importerID: "racerender-csv", circuitID: nil,
            car: car)
        entry.trackName = "Stadium"
        entry.bestLap = entry.bestLap.map { $0 + slower }
        try logbook.save(entry)
        return try #require(logbook.entry(id: entry.id))
    }

    /// The session's file as a video has it: with `copy` of the Logbook's mapping, or a chain of its own.
    func data(_ entry: LogbookEntry, copy: AttributeMappingTable?, own: AttributeMappingTable = none) -> Input {
        var settings = DataInputSettings(attributeMappings: own)
        settings.importerID = "racerender-csv"
        settings.logbookEntryID = entry.id
        settings.logbookMapping = copy
        return Input(
            label: entry.car, source: MediaReference(path: entry.file.path), kind: .data(settings))
    }

    func load(
        _ project: Project, reusing previous: ProjectCompiler.LoadedProject? = nil,
        settings: AttributeMappingTable = none
    ) async throws -> ProjectCompiler.LoadedProject {
        try await ProjectCompiler.$scopedLogbookDirectory.withValue(logbook.directory) {
            let loaded = try await ProjectCompiler.load(
                project, location: location, reusing: previous, globalAttributeMappings: settings)
            #expect(loaded.problems.isEmpty)
            return loaded
        }
    }

    /// The top speed `input` was read with, in metres a second.
    func top(_ input: Input, in loaded: ProjectCompiler.LoadedProject) throws -> Double {
        let channel = try #require(loaded.sessions[input.id]?[.speed])
        let value = try #require(channel.maxValue)
        return try #require(channel.unit.convert(value, to: .metersPerSecond))
    }

    func near(_ a: Double, _ b: Double) -> Bool { abs(a / b - 1) < 1e-6 }

    // MARK: - Its own data

    /// Two sessions of two cars in one video: each through its own car's.
    @Test func twoSessionsAreEachReadThroughTheirOwnCar() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (red, blue) = (try session("red.csv", car: "Red"), try session("blue.csv", car: "Blue"))
        try logbook.changeMappings([
            .init(at: .car("Red"), rows: Self.metres.rows), .init(at: .car("Blue"), rows: Self.kilometres.rows),
        ])
        let mappings = logbook.mappings(allSessions: Self.none)
        let first = data(red, copy: mappings.inForce(for: red))
        let second = data(blue, copy: mappings.inForce(for: blue))
        var project = Project(inputs: [first, second])
        // A level of the video's own, as an old file added beside them has, reaches neither.
        project.settings.attributeMappings = AttributeMappingTable([Self.speed: AttributeMapping(sourceUnit: "ft/s")])
        let loaded = try await load(project)
        #expect(try near(top(first, in: loaded), top(second, in: loaded) * 3.6))
        let plain = try await load(Project(inputs: [data(red, copy: Self.none)]))
        #expect(try near(top(first, in: loaded), top(plain.project.inputs[0], in: plain) / Self.mph))
    }

    /// The same file on a Mac with another mapping in Settings and no Logbook: read, and shown, the same.
    @Test func itIsTheSameOnAnotherMac() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let red = try session("red.csv", car: "Red")
        var copy = Self.metres
        copy[Self.speed].displayUnit = "km/h"
        let settings = AttributeMappingTable([
            Self.speed: AttributeMapping(source: "throttle", sourceUnit: "km/h", displayUnit: "ft/s", reversed: true)
        ])
        let object = DisplayObject(
            label: "Speed", inputID: nil, frame: .full, kind: .textData(TextDataParams(channel: "speed", label: "")))
        for (mapping, follows) in [(copy, true), (Self.none, true), (nil, false)] {
            let input = data(red, copy: mapping)
            var shown = object
            shown.inputID = input.id
            if case .textData(var params) = shown.kind {
                params.speedUnit = .automatic
                shown.kind = .textData(params)
            }
            let project = Project(inputs: [input], displayObjects: [shown])
            let here = try await load(project)
            try? FileManager.default.removeItem(at: logbook.directory)
            let there = try await load(project, settings: settings)
            #expect((here.sessions[input.id]?.channels == there.sessions[input.id]?.channels) == follows)
            let units = [(here, Self.none), (there, settings)].map { loaded, table in
                RenderPlanner.displayUnits(
                    for: shown, in: project, sessions: loaded.sessions, appSpeedUnit: .automatic,
                    globalAttributeMappings: table
                ).conversion(for: Self.speed)
            }
            #expect((units[0] == units[1]) == follows)
            if mapping == copy { #expect(units[0]?.to == .kilometersPerHour) }
        }
    }

    // MARK: - Reading it again

    /// Only what the file is read with reads it again: not the unit a value is shown in, not the level a
    /// state counts as on at, and not taking a copy that says what the video's own chain did.
    @Test func onlyWhatReadsTheFileReadsItAgain() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let red = try session("red.csv", car: "Red")
        let input = data(red, copy: nil, own: Self.metres)
        var project = Project(inputs: [input])
        project.settings.attributeMappings = AttributeMappingTable(["brake": AttributeMapping(reversed: true)])
        let loaded = try await load(project)
        func unchanged(
            _ change: (inout DataInputSettings) -> Void = { _ in }, settings: AttributeMappingTable = Self.none,
            video: AttributeMappingTable? = nil
        ) throws -> Bool {
            var edited = project
            var own = try #require(input.dataSettings)
            change(&own)
            edited.inputs[0].kind = .data(own)
            if let video { edited.settings.attributeMappings = video }
            return ProjectCompiler.isUnchanged(edited.inputs[0], in: edited, since: loaded, global: settings)
        }
        let shown = AttributeMappingTable([
            Self.speed: AttributeMapping(displayUnit: "km/h"), "absActive": AttributeMapping(threshold: 3),
        ])
        #expect(try unchanged())
        #expect(try unchanged { $0.attributeMappings[Self.speed].displayUnit = "km/h" })
        #expect(try unchanged(settings: shown))
        #expect(try unchanged(settings: Self.kilometres), "the file's own is over it")
        #expect(try !unchanged { $0.attributeMappings = Self.kilometres })
        #expect(try !unchanged(settings: AttributeMappingTable(["rpm": AttributeMapping(source: "speed")])))
        #expect(try !unchanged(video: Self.none))
        #expect(try !unchanged { $0.smoothingSeconds = 1 })
        // Following: the same words are the same reading, and Settings is out of it.
        let same = Self.metres.filled(from: project.settings.attributeMappings)
        #expect(try unchanged { $0.logbookMapping = same.filled(from: shown) })
        #expect(try unchanged({ $0.logbookMapping = same }, settings: Self.kilometres))
        #expect(try !unchanged { $0.logbookMapping = Self.none })
    }

    // MARK: - What it draws of other sessions

    /// The quickest speed of the personal best and of the coaching reference, in metres a second.
    func references(_ loaded: ProjectCompiler.LoadedProject) throws -> [Double] {
        let id = try #require(loaded.project.dataInputs.first?.id)
        let best = try #require(loaded.personalBests[id]?.channels[.speed]?.max())
        let reference = try #require(loaded.coaching[id])
        #expect(reference.referencePhrase.hasPrefix("Stadium"), "read against the Logbook's session")
        return [best, try #require(reference.reference.channels[.speed]?.max())]
    }

    /// A timer against the personal best and a callout against a lap of the Logbook, both of `best`.
    func video(of own: Input, against best: LogbookEntry) -> Project {
        let timer = DisplayObject(
            label: "D", inputID: own.id, frame: .full,
            kind: .timer(TimerParams(mode: .deltaToBest, deltaReference: .personalBest)))
        let callout = DisplayObject(
            label: "C", inputID: own.id, frame: .full, kind: .cornerCallout(CornerCalloutParams()))
        var project = Project(inputs: [own], displayObjects: [timer, callout])
        project.coaching = CoachingSettings(dataInputID: own.id, reference: .logbook(entryID: best.id, lap: nil))
        return project
    }

    /// Through its own car's mapping, which is not the video's; and in a video with a chain of its own,
    /// with none, as every video drew it.
    @Test func aLapOfAnotherSessionIsReadThroughThatSessionsChain() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (best, visit) = (try session("best.csv", car: "Blue"), try session("own.csv", car: "Red", slower: 1))
        let own = video(of: data(visit, copy: nil), against: best)
        let follower = video(of: data(visit, copy: Self.kilometres), against: best)
        let plain = try references(try await load(own))
        #expect(try references(try await load(follower)) == plain, "nothing is mapped for it yet")
        try logbook.changeMappings([
            .init(at: .car("Red"), rows: Self.kilometres.rows), .init(at: .car("Blue"), rows: Self.metres.rows),
        ])
        #expect(try references(try await load(own)) == plain)
        for speed in try references(try await load(follower)) { #expect(near(speed, plain[0] / Self.mph)) }
        // The mapping for all sessions is part of that chain, and the one in Settings is that.
        try logbook.changeMappings([.init(at: .car("Blue"), from: Self.metres, to: Self.none)])
        #expect(try references(try await load(own, settings: Self.metres)) == plain)
        for speed in try references(try await load(follower, settings: Self.metres)) {
            #expect(near(speed, plain[0] / Self.mph))
        }
    }

    /// The mapping is the Logbook's, and nothing in the video changes with it: the lap a compile has is
    /// read again when it would be read otherwise now, and only then.
    @Test func aLapOfAnotherSessionIsReadAgainWhenItsMappingChanges() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (best, visit) = (try session("best.csv", car: "Blue"), try session("own.csv", car: "Red", slower: 1))
        let own = video(of: data(visit, copy: nil), against: best)
        let follower = video(of: data(visit, copy: Self.none), against: best)
        let (ownBefore, before) = (try await load(own), try await load(follower))
        let plain = try references(before)
        try logbook.changeMappings([.init(at: .car("Blue"), rows: Self.metres.rows)])
        #expect(try references(try await load(own, reusing: ownBefore)) == plain)
        let after = try await load(follower, reusing: before)
        for speed in try references(after) { #expect(near(speed, plain[0] / Self.mph)) }
        // With its file gone, only a lap that is kept is still there. The unit it is shown in, or another
        // car's mapping, does not have it read again.
        try FileManager.default.removeItem(at: URL(fileURLWithPath: best.file.path))
        try logbook.changeMappings([
            .init(at: .car("Blue"), rows: [Self.speed: AttributeMapping(sourceUnit: "m/s", displayUnit: "km/h")]),
            .init(at: .car("Red"), rows: Self.kilometres.rows),
        ])
        let kept = try await load(follower, reusing: after)
        #expect(try references(kept) == references(after))
        try logbook.changeMappings([.init(at: .car("Blue"), rows: Self.kilometres.rows)])
        let gone = try await load(follower, reusing: kept)
        #expect(gone.personalBests.isEmpty && gone.personalBestReadings.isEmpty)
    }

    /// Before a video with a chain of its own follows: which of its laps from the Logbook would be read anew.
    /// Its own file may be read the same either way.
    @Test func theLapsThatFollowingWouldReadAnewAreKnown() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (best, visit) = (try session("best.csv", car: "Blue"), try session("own.csv", car: "Red", slower: 1))
        let project = video(of: data(visit, copy: nil), against: best)
        let id = project.inputs[0].id
        func anew(_ loaded: ProjectCompiler.LoadedProject) -> Set<UUID> {
            loaded.lapsReadAnew(ifFollows: id) { session in
                logbook.entry(id: session).map { [logbook.mappings(allSessions: Self.none).inForce(for: $0)] } ?? []
            }
        }
        let loaded = try await load(project)
        #expect(anew(loaded).isEmpty, "read with none, and none is set")
        // What it is shown in reads no lap again; the unit of its column does.
        let shown = AttributeMappingTable([Self.speed: AttributeMapping(displayUnit: "km/h")])
        try logbook.changeMappings([.init(at: .car("Blue"), rows: shown.rows)])
        #expect(anew(loaded).isEmpty)
        try logbook.changeMappings([.init(at: .car("Blue"), rows: Self.metres.rows)])
        #expect(anew(loaded) == [best.id])
        // The timer alone, and compiled again from what was kept; then the callout alone.
        var timer = project
        timer.coaching = nil
        #expect(anew(try await load(timer)) == [best.id])
        #expect(anew(try await load(timer, reusing: loaded)) == [best.id])
        var callout = project
        callout.displayObjects.removeFirst()
        #expect(anew(try await load(callout)) == [best.id])
        // Nothing drawn from it, or a file that follows already.
        #expect(anew(try await load(Project(inputs: project.inputs))).isEmpty)
        let follower = video(of: data(visit, copy: Self.none), against: best)
        let following = try await load(follower)
        #expect(following.lapsReadAnew(ifFollows: follower.inputs[0].id) { _ in [Self.metres] }.isEmpty)
    }
}

// MARK: - Taking the Logbook's

extension VideoMappingReadingTests {
    /// The car is mapped another way while the video is open: the copy is replaced, then the file read again,
    /// once, and what was worked out from it is worked out again (#988 for a video that follows).
    @Test func aChangeInTheLogbookIsTakenThenRead() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let red = try session("red.csv", car: "Red")
        var project = Project(
            inputs: [data(red, copy: Self.none)],
            displayObjects: [
                DisplayObject(label: "C", inputID: nil, frame: .full, kind: .cornerCallout(CornerCalloutParams()))
            ])
        project.displayObjects[0].inputID = project.inputs[0].id
        let id = project.inputs[0].id
        let before = try await load(project)
        let slow = try #require(before.coaching[id]?.reference.channels[.speed]?.max())
        try logbook.changeMappings([.init(at: .car("Red"), rows: Self.metres.rows)])
        let mappings = logbook.mappings(allSessions: Self.none)
        let changes = project.followMappings { logbook.entry(id: $0).map(mappings.inForce(for:)) }
        #expect(changes.map(\.input) == [id] && changes.first?.roles == [Self.speed])
        #expect(!ProjectCompiler.isUnchanged(project.inputs[0], in: project, since: before, global: Self.none))
        let after = try await load(project, reusing: before)
        let fast = try #require(after.coaching[id]?.reference.channels[.speed]?.max())
        #expect(near(fast, slow / Self.mph))
        // Taken: nothing more to take, and nothing to read.
        #expect(project.followMappings { logbook.entry(id: $0).map(mappings.inForce(for:)) }.isEmpty)
        #expect(ProjectCompiler.isUnchanged(project.inputs[0], in: project, since: after, global: Self.none))
    }

    /// Which laps of other sessions a compiled video would have to read again, by their sessions.
    @Test func aCompiledVideoSaysHowItReadTheLogbooksLaps() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let (best, visit) = (try session("best.csv", car: "Blue"), try session("own.csv", car: "Red", slower: 1))
        #expect(try await load(video(of: data(visit, copy: nil), against: best)).logbookLapKeys.isEmpty)
        let follower = try await load(video(of: data(visit, copy: Self.none), against: best))
        #expect(follower.logbookLapKeys == [best.id: ""])
        try logbook.changeMappings([.init(at: .car("Blue"), rows: Self.metres.rows)])
        let after = try await load(follower.project, reusing: follower)
        #expect(after.logbookLapKeys == [best.id: Self.metres.readingKey])
    }

    /// A file added by hand is told from another export of the same drive, whose columns have other names.
    @Test func anotherExportOfASessionIsKnownForOne() throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let red = try session("red.csv", car: "Red")
        func enrol(_ name: String) throws -> ProjectLogbook.Enrolment {
            let url = directory.appending(path: name)
            if name != "red.csv" {
                try (Data(contentsOf: CornerExportsTests.fixture) + Data("# \(name)\n".utf8)).write(to: url)
            }
            return try ProjectLogbook.enter(
                .init(url: url, session: FormatDetector.importSession(at: url), importerID: "racerender-csv"),
                into: logbook)
        }
        let same = try enrol("red.csv")
        #expect(same.entry.id == red.id && !same.isOtherExport)
        let other = try enrol("again.csv")
        #expect(other.entry.id == red.id && other.isOtherExport)
    }
}
