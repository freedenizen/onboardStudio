import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("Coaching settings")
struct CoachingSettingsTests {
    @Test func theSettingsRoundTripAndAreAbsentInOlderProjects() throws {
        let data = Input(label: "Data", source: MediaReference(path: "/tmp/s.csv"), kind: .data(DataInputSettings()))
        let other = Input(label: "Other", source: MediaReference(path: "/tmp/o.csv"), kind: .data(DataInputSettings()))
        var project = Project(inputs: [data, other])
        #expect(project.coaching == nil)
        project.coaching = CoachingSettings(
            dataInputID: data.id, lap: 5, reference: .otherInput(dataInputID: other.id, lap: 2))
        let reopened = try Project.decode(try project.encoded())
        #expect(reopened.coaching == project.coaching)
        for reference in [
            CoachingSettings.Reference.sessionBest, .lap(3), .fastestRolling, .compositeOptimal,
            .logbook(entryID: UUID(), lap: 4), .logbook(entryID: UUID(), lap: nil),
        ] {
            project.coaching = CoachingSettings(dataInputID: data.id, reference: reference)
            #expect(try Project.decode(try project.encoded()).coaching?.reference == reference)
        }
        // A project saved before the window existed has no key, and opens with none.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        json["coaching"] = nil
        let older = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(older.coaching == nil)
    }

    /// A data file reads the marks of its session, and the project's own where there is none, where it was in the
    /// video before (schema 25), or was relinked to another file (#937).
    @Test func aDataFileIsReadWithTheMarksOfItsSession() throws {
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/s.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        let (theirs, own) = ([TrafficSpan(start: 1, end: 2)], [TrafficSpan(start: 5, end: 6, kind: .flag)])
        entry.coaching = CoachingSettings(dataInputID: InputID(entry.id), traffic: theirs)
        var settings = DataInputSettings()
        settings.logbookEntryID = entry.id
        let input = Input(label: "s", source: MediaReference(path: "/tmp/s.csv"), kind: .data(settings))
        var project = Project(inputs: [input])
        project.coaching = CoachingSettings(dataInputID: input.id, traffic: own)
        func marks(_ project: Project, _ entry: LogbookEntry?) -> [TrafficSpan] {
            project.traffic(for: input.id) { id in entry.flatMap { $0.id == id ? $0 : nil } }
        }
        #expect(marks(project, entry) == theirs)
        #expect(marks(project, nil) == own, "a session the Logbook has not")
        entry.coaching = nil
        #expect(marks(project, entry).isEmpty, "none marked is none")
        entry.coaching = CoachingSettings(dataInputID: InputID(entry.id), traffic: theirs)

        var relinked = project
        relinked.inputs[0].changeDataSettings { $0.mappingDetached = true }
        #expect(marks(relinked, entry) == own)

        var root = try #require(try JSONSerialization.jsonObject(with: project.encoded()) as? [String: Any])
        root["schemaVersion"] = 25
        let opened = try Project.decode(JSONSerialization.data(withJSONObject: root))
        #expect(opened.dataInputs.first?.dataSettings?.legacyOwnTraffic == true && marks(opened, entry) == own)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 26)
        #expect(try marks(Project.decode(opened.encoded()), entry) == own, "and once it is saved again")
        #expect(try marks(Project.decode(project.encoded()), entry) == theirs)
    }

    /// A new video of a session begins with the lap and the comparison, and with no copy of what is marked on it (#937).
    @Test func aVideoBeginsWithWhatItsSessionIsComparedWith() {
        func file(_ name: String) -> Input {
            Input(label: name, source: MediaReference(path: "/tmp/\(name).csv"), kind: .data(DataInputSettings()))
        }
        let (data, other) = (file("s"), file("o"))
        var entry = LogbookEntry(
            file: .init(path: "/nowhere/s.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        entry.coaching = CoachingSettings(
            dataInputID: InputID(UUID()), lap: 2, reference: .lap(3), alignByPosition: true,
            dismissedTraffic: [.init(start: 1, end: 2)])
        #expect(entry.coaching?.hasMarks == true)

        var video = Project(inputs: [data])
        video.beginComparison(of: data.id, from: entry)
        let begun = CoachingSettings(dataInputID: data.id, lap: 2, reference: .lap(3), alignByPosition: true)
        #expect(video.coaching == begun && !begun.hasMarks)
        // What is chosen stays, and so does a video that has data already.
        entry.coaching?.lap = 1
        video.beginComparison(of: data.id, from: entry)
        #expect(video.coaching == begun)
        var second = Project(inputs: [other, data])
        second.beginComparison(of: data.id, from: entry)
        #expect(second.coaching == nil)
        // Another file added with it takes nothing from it.
        var both = Project(inputs: [data, other])
        both.beginComparison(of: other.id, from: entry)
        #expect(both.coaching == nil)
        both.beginComparison(of: data.id, from: entry)
        #expect(both.coaching?.dataInputID == data.id)
        // A lap of another file of some video is not one this has.
        entry.coaching?.reference = .otherInput(dataInputID: other.id, lap: 4)
        video.coaching = nil
        video.beginComparison(of: data.id, from: entry)
        #expect(video.coaching?.reference == .sessionBest && video.coaching?.lap == 1)
    }

    /// What asks for the comparison beside it, which is what draws from it.
    @Test func whatComparesLapsIsWhatDrawsThem() {
        var graph = GraphParams(series: [])
        #expect(!DisplayObjectKind.graph(graph).comparesLaps)
        (graph.axis, graph.compareBestLap, graph.ghost) = (.lap, true, .coachingReference)
        #expect(DisplayObjectKind.graph(graph).comparesLaps)
        var map = TrackMapParams()
        #expect(!DisplayObjectKind.trackMap(map).comparesLaps)
        map.colorByDelta = true
        #expect(DisplayObjectKind.trackMap(map).comparesLaps)
        #expect(DisplayObjectKind.cornerCallout(CornerCalloutParams()).comparesLaps)
        #expect(!DisplayObjectKind.text(TextParams(text: "A")).comparesLaps)
    }

    @Test func liningUpByPositionIsOffUnlessAskedAndAbsentInOlderSettings() throws {
        let data = Input(label: "Data", source: MediaReference(path: "/tmp/s.csv"), kind: .data(DataInputSettings()))
        var project = Project(inputs: [data])
        project.coaching = CoachingSettings(dataInputID: data.id, lap: 2, alignByPosition: true)
        let reopened = try Project.decode(try project.encoded())
        #expect(reopened.coaching?.alignByPosition == true)
        // Settings saved before the option existed have no key and read as off.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        var coaching = try #require(json["coaching"] as? [String: Any])
        coaching["alignByPosition"] = nil
        json["coaching"] = coaching
        let older = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(older.coaching?.alignByPosition == false)
        #expect(older.coaching?.lap == 2)
    }

    @Test func trafficMarksRoundTripApplyToTheirInputAndAreAbsentInOlderSettings() throws {
        let data = Input(label: "Data", source: MediaReference(path: "/tmp/s.csv"), kind: .data(DataInputSettings()))
        let other = Input(label: "Other", source: MediaReference(path: "/tmp/o.csv"), kind: .data(DataInputSettings()))
        var project = Project(inputs: [data, other])
        let marks = [TrafficSpan(start: 100, end: 112.5), TrafficSpan(start: 300, end: 340, kind: .flag)]
        project.coaching = CoachingSettings(dataInputID: data.id, lap: 2, traffic: marks)
        let reopened = try Project.decode(try project.encoded())
        #expect(reopened.coaching?.traffic == marks)
        #expect(reopened.coaching?.traffic(for: data.id) == marks)
        #expect(reopened.coaching?.traffic(for: other.id).isEmpty == true)
        // Settings saved before marks existed have no key and read as none.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        var coaching = try #require(json["coaching"] as? [String: Any])
        coaching["traffic"] = nil
        json["coaching"] = coaching
        let older = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(older.coaching?.traffic.isEmpty == true)
        #expect(older.coaching?.lap == 2)
    }

    @Test func dismissedSuggestionsRoundTripApplyToTheirInputAndAreAbsentInOlderSettings() throws {
        let data = Input(label: "Data", source: MediaReference(path: "/tmp/s.csv"), kind: .data(DataInputSettings()))
        let other = Input(label: "Other", source: MediaReference(path: "/tmp/o.csv"), kind: .data(DataInputSettings()))
        var project = Project(inputs: [data, other])
        let dismissed = [LapProfile.Window(start: 210, end: 224.5)]
        project.coaching = CoachingSettings(dataInputID: data.id, lap: 2, dismissedTraffic: dismissed)
        let reopened = try Project.decode(try project.encoded())
        #expect(reopened.coaching?.dismissedTraffic == dismissed)
        #expect(reopened.coaching?.dismissedTraffic(for: data.id) == dismissed)
        #expect(reopened.coaching?.dismissedTraffic(for: other.id).isEmpty == true)
        // Settings saved before suggestions existed have no key and read as none dismissed.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        var coaching = try #require(json["coaching"] as? [String: Any])
        coaching["dismissedTraffic"] = nil
        json["coaching"] = coaching
        let older = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(older.coaching?.dismissedTraffic.isEmpty == true)
        #expect(older.coaching?.lap == 2)
    }

    @Test func lapsLeftOutRoundTripApplyToTheirInputAndAreAbsentInOlderSettings() throws {
        let data = Input(label: "Data", source: MediaReference(path: "/tmp/s.csv"), kind: .data(DataInputSettings()))
        let other = Input(label: "Other", source: MediaReference(path: "/tmp/o.csv"), kind: .data(DataInputSettings()))
        var project = Project(inputs: [data, other])
        let marks = [LapMark(time: 130.5, reason: .offTrack), LapMark(time: 260, reason: .flag)]
        project.coaching = CoachingSettings(dataInputID: data.id, lap: 2, lapMarks: marks)
        let reopened = try Project.decode(try project.encoded())
        #expect(reopened.coaching?.lapMarks == marks)
        #expect(reopened.coaching?.lapMarks(for: data.id) == marks)
        #expect(reopened.coaching?.lapMarks(for: other.id).isEmpty == true)
        // Settings saved before #554 have no key: every lap counts.
        var json = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        var coaching = try #require(json["coaching"] as? [String: Any])
        coaching["lapMarks"] = nil
        json["coaching"] = coaching
        let older = try Project.decode(try JSONSerialization.data(withJSONObject: json))
        #expect(older.coaching?.lapMarks.isEmpty == true)
        #expect(older.coaching?.lap == 2)
    }
}
