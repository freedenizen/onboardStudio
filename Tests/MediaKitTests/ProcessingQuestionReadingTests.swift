import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #935: a video of an earlier version that is asked whose processing it is to have, through the files: what it reads
/// before an answer is what it read, and what it reads after one is what the answer said.
@Suite("What a video of an earlier version reads before and after it is answered (#935)", .serialized)
struct ProcessingQuestionReadingTests {
    let videos = VideoProcessingReadingTests()
    static let car = DataProcessing(
        deriveHeadingFromPosition: false, resampleHertz: 5, smoothingSeconds: 1,
        calculatedFields: [
            CalculatedFieldSpec(name: "kph", expression: "speed * 3", unit: "km/h"),
            CalculatedFieldSpec(name: "rate", expression: "speed / 2"),
        ])
    static let own = CalculatedFieldSpec(name: "kph", expression: "speed * 3.6", unit: "km/h")

    /// The session's file in a video of schema 22, smoothed there, as this build opens it.
    private func earlierVideo(of entry: LogbookEntry, _ mappings: LogbookMappings) throws -> Project {
        var project = try videos.video(of: entry, mappings)
        project.useOwnProcessing(project.inputs[0].id)
        project.inputs[0].changeDataSettings {
            $0.takeProcessing(DataProcessing(smoothingSeconds: 3, calculatedFields: [Self.own]))
        }
        project.schemaVersion = 22
        return try Project.decode(try project.encoded())
    }

    private func question(_ project: Project, _ entry: LogbookEntry, _ mappings: LogbookMappings) -> ProcessingQuestion?
    {
        project.processingQuestion(files: [project.inputs[0].id: entry.id], in: mappings) {
            $0 == entry.id ? entry : nil
        }
    }

    /// The session has other settings, the bar is up, and then it is closed: the laps, the positions and all the rest
    /// are what the file gave the version that saved it, and closing the bar reads no file again.
    @Test func itReadsWhatItReadWhileItIsAskedAndAfterItIsClosed() async throws {
        defer { videos.forget() }
        let entry = try videos.drives.timedInAHairpin()
        let mappings = VideoProcessingReadingTests.mappings(Self.car)
        var project = try earlierVideo(of: entry, mappings)
        // As that version read it: nothing of the question, or of following, is there.
        var before = project
        before.inputs[0].changeDataSettings { $0.isProcessingUnanswered = false }
        let old = try await videos.session(before)

        #expect(question(project, entry, mappings)?.movesPositions == true)
        #expect(project.followProcessing { _ in mappings.processing(for: entry) }.isEmpty, "it followed unasked")
        let asked = try await videos.load(project)
        let id = project.inputs[0].id
        #expect(asked.sessions[id]?.channels == old.channels && asked.sessions[id]?.laps == old.laps)

        let up = project
        project.answerProcessingQuestion(id)
        #expect(question(project, entry, mappings) == nil)
        #expect(ProjectCompiler.isUnchanged(project.inputs[0], in: project, since: asked, global: .init()))
        #expect(!ProjectCompiler.needsRecompile(from: up, to: project))
        #expect(try await videos.session(project).channels == old.channels)
    }

    /// Of a project written by the build at schema 22, whose sessions a Logbook has with nothing set.
    @Test func theFixtureOfSchema22IsAskedAboutBothItsFiles() async throws {
        var project = try Schema22ProjectTests.location.load()
        let before = try await Schema22ProjectTests.load(project)
        let entries = Dictionary(
            uniqueKeysWithValues: try project.dataInputs.map { input in
                let session = try #require(input.dataSettings?.logbookEntryID)
                return (
                    session,
                    LogbookEntry(
                        id: session,
                        file: .init(path: "/x.csv", contentHash: "a", byteCount: 1, importerID: "racerender-csv"))
                )
            })
        let files = project.dataInputs.reduce(into: [InputID: UUID]()) { $0[$1.id] = $1.dataSettings?.logbookEntryID }
        var asked: [InputID] = []
        while let question = project.processingQuestion(files: files, in: .init(), entry: { entries[$0] }) {
            asked.append(question.input)
            project.answerProcessingQuestion(question.input)
        }
        #expect(asked == project.dataInputs.map(\.id))
        #expect(!ProjectCompiler.needsRecompile(from: before.project, to: project))
    }

    /// Save to the Session: every channel is as the video had it, but for the positions and the distance, which are as
    /// recorded, and with them what is worked out from them. The Logbook then reads the session just so. The car sets
    /// other values for everything, and a field of the same name; its field of another name arrives too.
    @Test func savingToTheSessionKeepsTheReadingApartFromThePositions() async throws {
        defer { videos.forget() }
        var entry = try videos.drives.timedInAHairpin()
        let mappings = VideoProcessingReadingTests.mappings(Self.car)
        var project = try earlierVideo(of: entry, mappings)
        let id = project.inputs[0].id
        let old = try await videos.session(project)
        let asked = try #require(question(project, entry, mappings))
        #expect(asked.arriving == ["rate"])

        let settings = try #require(project.inputs[0].dataSettings)
        entry.ownProcessing = try #require(LogbookMappingEdit(saving: settings, to: entry).processing).new
        project.answerProcessingQuestion(id)
        project.useLogbookProcessing(id, copy: mappings.processing(for: entry))
        let new = try await videos.session(project)
        let positions: Set<ChannelRole> = [.latitude, .longitude, .distance, .heading]
        let roles = Set(old.channels.keys).subtracting(positions)
        try #require(roles.isSuperset(of: [.speed, .aux("kph")]))
        for role in roles { #expect(new[role]?.values == old[role]?.values, "\(role.identifier) is another") }
        // The averaged line missed laps that the recorded one has, which the bar said can change, and with them
        // there are the channels that compare laps.
        #expect(new.laps.filter(\.isComplete).count > old.laps.filter(\.isComplete).count)
        let ofLaps: Set<ChannelRole> = [.lapDelta, .speedDelta, .projectedLap]
        let (had, has) = (Set(old.channels.keys), Set(new.channels.keys).subtracting(ofLaps))
        #expect(has == had.union([.aux("rate")]))
        #expect(new[.latitude] != old[.latitude] && !new.positionsWorkedOn && old.positionsWorkedOn)

        let logbooks = try #require(LogbookReferences.load(entry, through: mappings, tracks: nil))
        #expect(new.channels == logbooks.channels && new.laps == logbooks.laps)
        // Had only what differs from nothing been written, the car's would show through.
        var less = entry
        less.ownProcessing = DataProcessing(smoothingSeconds: 3, calculatedFields: [Self.own])
        #expect(mappings.processing(for: less) != mappings.processing(for: entry))
    }
}
