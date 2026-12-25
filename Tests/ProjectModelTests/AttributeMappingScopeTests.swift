import Foundation
import Testing

@testable import ProjectModel

/// The attribute window remembers which level it was editing between launches (#200).
@Suite("Attribute mapping scope")
struct AttributeMappingScopeTests {
    @Test(arguments: [AttributeMappingScope.global, .car, .session, .project, .input(InputID())])
    func survivesARoundTripThroughStorage(scope: AttributeMappingScope) {
        #expect(AttributeMappingScope(storageValue: scope.storageValue) == scope)
    }

    /// Something this build does not recognise is no scope at all, so the window falls back to its
    /// default rather than editing a level nobody chose.
    @Test(arguments: ["", "Global", "input:", "input:not-a-uuid", "object:6F9619FF-8B86-D011-B42D-00C04FC964FF"])
    func anUnrecognisedValueIsNil(value: String) {
        #expect(AttributeMappingScope(storageValue: value) == nil)
    }

    @Test func onlyAFileScopeNamesAnInputAndOnlyTheVideosOwnAreItsUndo() {
        let id = InputID()
        #expect(AttributeMappingScope.input(id).inputID == id)
        #expect(AttributeMappingScope.project.inputID == nil)
        #expect(AttributeMappingScope.input(id).isVideos && AttributeMappingScope.project.isVideos)
        #expect([AttributeMappingScope.global, .car, .session].allSatisfy { !$0.isVideos })
    }
}

/// #932: the session or the car the window was opened on, and what it falls back to when that is gone.
@Suite("What the Attributes window is about (#932)")
struct AttributeWindowPlaceTests {
    static let id = UUID()

    /// A video that maps these files itself.
    private static func levels(of files: [InputID]) -> VideoMappingLevels {
        var levels = VideoMappingLevels()
        (levels.files, levels.hasVideoLevel) = (files, true)
        return levels
    }

    private func place(
        _ subject: AttributeSubject?, _ scope: AttributeMappingScope?, carOfSession: String? = nil,
        cars: [String] = [], inputs: [InputID]? = nil
    ) -> AttributeWindowPlace {
        AttributeWindowPlace(
            subject: subject, scope: scope, carOfSession: { $0 == Self.id ? carOfSession : nil },
            isKnownCar: { name in cars.contains { Garage.same($0, name) } }, video: inputs.map(Self.levels(of:)))
    }

    @Test(arguments: [
        AttributeSubject.session(id, car: "Red: the 2nd"), .session(id, car: ""), .car("Club: Car"),
    ])
    func aSubjectSurvivesARoundTripThroughStorage(subject: AttributeSubject) {
        #expect(AttributeSubject(storageValue: subject.storageValue) == subject)
    }

    @Test(arguments: ["", "car", "car:", "session:", "session:not-a-uuid:Red", "video:x"])
    func anUnrecognisedSubjectIsNil(value: String) {
        #expect(AttributeSubject(storageValue: value) == nil)
    }

    @Test func theWindowOpensOnTheCarAndOnTheSessionWhenItNamesNone() {
        let red = LogbookMappingsTests.entry("a", car: " Red ")
        #expect(AttributeSubject(red) == .session(red.id, car: "Red"))
        #expect(AttributeSubject(red).openingScope == .car)
        #expect(AttributeSubject(LogbookMappingsTests.entry("b")).openingScope == .session)
        #expect(AttributeSubject(LogbookMappingsTests.entry("c", car: "  ")).openingScope == .session)
        #expect(AttributeSubject.car("Red").openingScope == .car)
    }

    @Test func aSessionIsShownWithTheCarItNamesNow() {
        let shown = place(.session(Self.id, car: "Red"), .session, carOfSession: "Blue")
        #expect(shown.subject == .session(Self.id, car: "Blue"))
        #expect(shown.scope == .session, "it is the session's own mapping still")
        #expect(place(.session(Self.id, car: "Red"), .global, carOfSession: "Blue").scope == .global)
        #expect(place(.session(Self.id, car: "Red"), .car, carOfSession: " red ").scope == .car)
    }

    /// This Car would mean another car than the one that was being mapped.
    @Test func aSessionGivenAnotherCarLeavesNoLevelUntilOneIsChosen() {
        let moved = place(.session(Self.id, car: "Red"), .car, carOfSession: "Blue", cars: ["Red", "Blue"])
        #expect(moved.scope == nil)
        #expect(moved.loss == .sessionMoved(from: "Red", to: "Blue"))
        #expect(moved.level(inVideo: nil) == nil)
        #expect(moved.subject == .session(Self.id, car: "Blue"), "what the sidebar offers to choose")
        let none = place(.session(Self.id, car: "Red"), .car, carOfSession: "")
        #expect(none.scope == nil && none.loss == .sessionMoved(from: "Red", to: nil))
    }

    @Test func aSessionTakenOutIsNotMadeItsCarOrAllSessions() {
        let gone = place(.session(Self.id, car: "Red"), .session, cars: ["red"])
        #expect(gone.scope == nil && gone.loss == .sessionGone)
        #expect(gone.subject == .car("Red"), "its car can be chosen")
        #expect(place(.session(Self.id, car: "Red"), .session).subject == nil)
        // The car's own mapping was on show, and is still there.
        #expect(place(.session(Self.id, car: "Red"), .car, cars: ["red"]).scope == .car)
        #expect(place(.session(Self.id, car: "Red"), .car).loss == .carGone("Red"))
    }

    @Test func aCarThatHasGoneIsNotMadeAllSessions() {
        let gone = place(.car("Red"), .car)
        #expect(gone.scope == nil && gone.loss == .carGone("Red"))
        #expect(gone.level(inVideo: ObjectIdentifier(Self.self)) == nil)
        // Chosen by hand it is all sessions, whatever became of the car.
        #expect(place(.car("Red"), .global).level(inVideo: nil) == .logbook(.allSessions))
        #expect(place(.car("Red"), .session, cars: ["Red"]).loss == .unknown)
        #expect(place(nil, .car).loss == .unknown)
    }

    /// A field may write as it goes away, when the window is on another level already.
    @Test func whatWasTypedBelongsToTheLevelItWasTypedOn() {
        let video = ObjectIdentifier(Self.self)
        let other = ObjectIdentifier(AttributeMappingScopeTests.self)
        func drawn(_ place: AttributeWindowPlace, choice: Int = 1, inVideo: ObjectIdentifier? = nil) -> DrawnLevel {
            DrawnLevel(place.level(inVideo: inVideo ?? video), choice: choice)
        }
        let red = drawn(place(.car("Red"), .car, cars: ["Red"]))
        #expect(red.target(now: red) == .logbook(.car("Red")))
        // The car renamed while it was being typed.
        let rosso = drawn(place(.car("Rosso"), .car, cars: ["Rosso"]))
        #expect(red.target(now: rosso) == .logbook(.car("Rosso")))
        // Another car chosen, all sessions chosen, and the car gone.
        #expect(red.target(now: drawn(place(.car("Blue"), .car, cars: ["Blue"]), choice: 2)) == nil)
        #expect(red.target(now: drawn(place(.car("Red"), .global))) == nil)
        #expect(red.target(now: drawn(place(.car("Red"), .car))) == nil)
        let session = drawn(place(.session(Self.id, car: "Red"), .session, carOfSession: "Red"))
        let moved = drawn(place(.session(Self.id, car: "Red"), .session, carOfSession: "Blue"))
        #expect(session.target(now: moved) == .logbook(.session(Self.id)))
        #expect(session.target(now: red) == nil)
        // The same level of another video is another level.
        let project = place(nil, .project, inputs: [])
        #expect(drawn(project).target(now: drawn(project, inVideo: other)) == nil)
        #expect(project.level(inVideo: nil) == nil)
    }

    @Test func aVideosLevelsNeedTheVideo() {
        let input = InputID()
        #expect(place(nil, .project).loss == .videoClosed)
        #expect(place(nil, .input(input)).loss == .videoClosed)
        #expect(place(nil, .project).scope == nil)
        #expect(place(nil, .project, inputs: []).scope == .project)
        #expect(place(nil, .input(input), inputs: [input]).scope == .input(input))
        #expect(place(nil, .input(input), inputs: [InputID()]).loss == .fileGone)
        #expect(place(nil, .input(input), inputs: [InputID()]).scope == nil)
        #expect(place(nil, nil, inputs: []).scope == .global)
        // The Logbook's subject stays while a video's level is on show.
        #expect(place(.session(Self.id, car: ""), .project, carOfSession: "Red", inputs: []).subject?.car == "Red")
    }

    /// #933: a file that follows the Logbook has no level in the video, and the window says where it went.
    @Test func aVideoThatFollowsTheLogbookHasNoLevelsOfItsOwn() {
        let (follower, own) = (InputID(), InputID())
        func place(_ scope: AttributeMappingScope, _ video: VideoMappingLevels) -> AttributeWindowPlace {
            AttributeWindowPlace(
                subject: nil, scope: scope, carOfSession: { _ in nil }, isKnownCar: { _ in false }, video: video)
        }
        var levels = VideoMappingLevels()
        levels.followers = [follower: Self.id]
        #expect(place(.input(follower), levels).loss == .followsLogbook)
        #expect(place(.project, levels).loss == .followsLogbook && place(.project, levels).scope == nil)
        #expect(place(.input(own), levels).loss == .fileGone)
        #expect(place(.global, levels).scope == .global)
        // Beside a file of its own the video has its level, and the follower still has none.
        (levels.files, levels.hasVideoLevel) = ([own], true)
        #expect(place(.project, levels).scope == .project && place(.input(own), levels).scope == .input(own))
        #expect(place(.input(follower), levels).loss == .followsLogbook)
    }

    @Test func aSessionGivenAnotherCarIsReadAgain() {
        let red = LogbookMappingsTests.entry("a", car: "Red")
        var blue = red
        blue.car = "Blue"
        var noted = red
        noted.notes = "Wet"
        let mappings = LogbookMappings()
        #expect(AttributeSampleRequest([red], mappings: mappings) != AttributeSampleRequest([blue], mappings: mappings))
        #expect(
            AttributeSampleRequest([red], mappings: mappings) == AttributeSampleRequest([noted], mappings: mappings))
    }

    @Test func theFilesToReadAreTheSessionsOwnOrTheNewestFirst() {
        var old = LogbookMappingsTests.entry("old", car: "Red")
        old.date = Date(timeIntervalSince1970: 1_600_000_000)
        let new = LogbookMappingsTests.entry("new", car: "red")
        var other = LogbookMappingsTests.entry("other", car: "Blue")
        other.date = nil
        let all = [other, old, new]
        #expect(AttributeSubject.sessionsToRead(for: AttributeSubject(old), in: all) == [old])
        #expect(AttributeSubject.sessionsToRead(for: .car("Red"), in: all) == [new, old])
        #expect(AttributeSubject.sessionsToRead(for: nil, in: all) == [new, old, other])
    }
}
