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

    private func place(
        _ subject: AttributeSubject?, _ scope: AttributeMappingScope?, carOfSession: String? = nil,
        cars: [String] = [], inputs: [InputID]? = nil
    ) -> AttributeWindowPlace {
        AttributeWindowPlace(
            subject: subject, scope: scope, carOfSession: { $0 == Self.id ? carOfSession : nil },
            isKnownCar: { name in cars.contains { Garage.same($0, name) } }, inputs: inputs)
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
        let shown = place(.session(Self.id, car: "Red"), .car, carOfSession: "Blue")
        #expect(shown.subject == .session(Self.id, car: "Blue"))
        #expect(shown.scope == .car)
        // Its car taken off: there is no car to map for.
        #expect(place(.session(Self.id, car: "Red"), .car, carOfSession: "").scope == .session)
    }

    @Test func aSessionTakenOutGoesToItsCarAndThenToAllSessions() {
        let toCar = place(.session(Self.id, car: "Red"), .session, cars: ["red"])
        #expect(toCar.subject == .car("Red"))
        #expect(toCar.scope == .car)
        let toAll = place(.session(Self.id, car: "Red"), .session)
        #expect(toAll.subject == nil)
        #expect(toAll.scope == .global)
        #expect(place(.car("Red"), .car).scope == .global)
        #expect(place(.car("Red"), .session, cars: ["Red"]).scope == .car, "opened on a car, there is no session")
    }

    @Test func aVideosLevelsNeedTheVideo() {
        let input = InputID()
        #expect(place(nil, .project).scope == .global)
        #expect(place(nil, .input(input)).scope == .global)
        #expect(place(nil, .project, inputs: []).scope == .project)
        #expect(place(nil, .input(input), inputs: [input]).scope == .input(input))
        #expect(place(nil, .input(input), inputs: [InputID()]).scope == .project)
        #expect(place(nil, nil, inputs: []).scope == .global)
        // The Logbook's subject stays while a video's level is on show.
        #expect(place(.session(Self.id, car: ""), .project, carOfSession: "Red", inputs: []).subject?.car == "Red")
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
