import Foundation
import Testing

@testable import ProjectModel

/// #932: what a row of the Attributes window shows at each level, where each value comes from, and
/// moving a row up to the car or to all sessions. The columns and units are invented.
@Suite("Attribute mapping chain (#932)")
struct AttributeMappingChainTests {
    typealias Table = AttributeMappingTable
    static let brake = "brake"
    static let speed = "speed"

    static let all = Table([
        brake: AttributeMapping(source: "all", displayUnit: "psi"), speed: AttributeMapping(displayUnit: "mph"),
    ])
    static let car = Table([brake: AttributeMapping(source: "wired", sourceUnit: "bar")])
    static let session = Table([brake: AttributeMapping(displayUnit: "kPa"), "rpm": AttributeMapping(source: "n")])
    static let mappings = LogbookMappings(allSessions: all, cars: [Car(name: "Red", attributeMappings: car)])

    // MARK: - The Logbook's chain

    @Test func aSessionsLevelFollowsItsCarAndThenAllSessions() {
        let chain = Self.mappings.chain(editing: .session, session: Self.session, car: "red")
        #expect(chain.own == Self.session)
        #expect(
            chain.inherited(Self.brake)
                == AttributeMapping(source: "wired", sourceUnit: "bar", displayUnit: "psi"))
        #expect(chain.resolved(Self.brake).displayUnit == "kPa")
        #expect(chain.origin(of: .source, for: Self.brake) == .car)
        #expect(chain.origin(of: .displayUnit, for: Self.brake) == .here)
        #expect(chain.inheritedOrigin(of: .displayUnit, for: Self.brake) == .allSessions)
        #expect(chain.origin(of: .threshold, for: Self.brake) == .data)
        #expect(chain.mappedRoles == [Self.brake, Self.speed, "rpm"])
    }

    /// The table resolved here is the one the session is read with: the window cannot show another.
    @Test func whatTheWindowShowsIsWhatTheSessionIsReadWith() {
        let entry = LogbookMappingsTests.entry("a", car: "Red", mapping: Self.session)
        let inForce = Self.mappings.inForce(for: entry)
        let chain = Self.mappings.chain(editing: .session, session: entry.ownMapping, car: entry.car)
        for role in chain.mappedRoles { #expect(chain.resolved(role) == inForce[role]) }
        let ofCar = Self.mappings.chain(editing: .car, session: Table(), car: "Red")
        for role in ofCar.mappedRoles { #expect(ofCar.resolved(role) == Self.mappings.inForce(forCar: "Red")[role]) }
    }

    @Test func aWiderLevelStillListsWhatANarrowerOneMaps() {
        let ofCar = Self.mappings.chain(editing: .car, session: Self.session, car: "Red")
        #expect(ofCar.own == Self.car)
        #expect(ofCar.resolved("rpm").isAutomatic, "the session's is not the car's")
        #expect(ofCar.mappedRoles.contains("rpm"))
        let everywhere = Self.mappings.chain(editing: .global, session: Self.session, car: "Red")
        #expect(everywhere.own == Self.all && everywhere.above.isEmpty)
        #expect(everywhere.mappedRoles.contains("rpm"))
    }

    @Test func aSessionWithNoCarFollowsAllSessions() {
        let chain = Self.mappings.chain(editing: .session, session: Table(), car: "")
        #expect(chain.above.map(\.origin) == [.allSessions])
        #expect(chain.resolved(Self.brake).source == "all")
    }

    // MARK: - The video's

    @Test func theVideosChainReadsAsItsResolverDoes() {
        let resolver = AttributeMappingResolver(global: Self.all, project: Self.car, input: Self.session)
        let file = resolver.chain(editing: .input(InputID()))
        for role in resolver.mappedRoles { #expect(file.resolved(role) == resolver.resolved(role)) }
        #expect(file.origin(of: .source, for: Self.brake) == .video)
        let video = resolver.chain(editing: .project)
        #expect(video.own == Self.car)
        #expect(video.inherited(Self.brake) == resolver.inherited(Self.brake, below: .project))
        #expect(video.mappedRoles == resolver.mappedRoles)
        #expect(resolver.chain(editing: .global).own == Self.all)
    }

    // MARK: - Where values come from, in words

    @Test func aRowSaysWhereItsValuesComeFrom() {
        let fields: [AttributeMappingField] = [.source, .sourceUnit, .displayUnit]
        let chain = Self.mappings.chain(editing: .session, session: Self.session, car: "Red")
        #expect(
            chain.provenance(of: Self.brake, showing: fields)
                == "column and unit from this car, display unit set here")
        #expect(chain.provenance(of: Self.brake, showing: [.source, .sourceUnit]) == "from this car")
        #expect(chain.provenance(of: "throttle", showing: fields) == "from the data")
        #expect(chain.provenance(of: Self.brake, showing: [.displayUnit]) == nil, "its own controls show it")
        #expect(chain.provenance(of: Self.brake, showing: []) == nil)
    }

    // MARK: - Moving a row up

    private func moved(
        _ role: String, from place: LogbookMappingPlace, own: Table = Table(), car: Table = Table(),
        all: Table = Table(), to target: LogbookMappingPlace
    ) -> LogbookMappings.Move? {
        LogbookMappings(allSessions: all, cars: [Car(name: "Red", attributeMappings: car)])
            .move(role, from: place, session: own, car: "Red", to: target)
    }

    @Test func aRowMovedToTheCarGoesOverTheCarsAndIsClearedOnTheSession() {
        let id = UUID()
        let move = moved(
            Self.brake, from: .session(id), own: .init([Self.brake: AttributeMapping(source: "own")]),
            car: .init([Self.brake: AttributeMapping(source: "wired", sourceUnit: "bar", reversed: true)]),
            to: .car("Red"))
        // The sign belonged to the car's column, and goes with it.
        #expect(
            move
                == .offered([
                    LogbookMappingEdit(at: .session(id), rows: [Self.brake: AttributeMapping()]),
                    LogbookMappingEdit(
                        at: .car("Red"), rows: [Self.brake: AttributeMapping(source: "own", sourceUnit: "bar")]),
                ]))
    }

    @Test func aRowIsNotMovedPastACarThatSetsItsOwn() {
        let session = LogbookMappingPlace.session(UUID())
        let own = Table([Self.brake: AttributeMapping(source: "own")])
        #expect(
            moved(
                Self.brake, from: session, own: own,
                car: .init([Self.brake: AttributeMapping(source: "wired")]), to: .allSessions) == .carSetsItsOwn)
        // The car sets another part of it, so the session reads the same after the move.
        let other = moved(
            Self.brake, from: session, own: own, car: .init([Self.brake: AttributeMapping(sourceUnit: "bar")]),
            to: .allSessions)
        #expect(other != .carSetsItsOwn && other != nil)
        #expect(moved(Self.brake, from: .car("Red"), car: own, to: .allSessions) != .carSetsItsOwn)
    }

    @Test func thereIsNothingToMoveFromAnEmptyRowOrDownwards() {
        let session = LogbookMappingPlace.session(UUID())
        #expect(moved(Self.brake, from: session, to: .car("Red")) == nil)
        #expect(moved(Self.brake, from: .allSessions, all: Self.all, to: .car("Red")) == nil)
        #expect(moved(Self.brake, from: .car("Red"), car: Self.car, to: session) == nil)
    }

    /// The key of what a session in the car reads through: its own table, the car's and all sessions'.
    private static func readingKey(_ tables: [Table]) -> String {
        var entry = LogbookEntry(
            file: .init(path: "/d/a.csv", contentHash: "a", byteCount: 1, importerID: "x"),
            date: Date(timeIntervalSince1970: 1_700_000_000), car: "Red")
        entry.ownMapping = tables[0]
        return LogbookMappings(allSessions: tables[2], cars: [Car(name: "Red", attributeMappings: tables[1])])
            .inForce(for: entry).readingKey
    }

    /// Whatever the three levels hold, an offered move leaves the row reading as it did.
    @Test func anOfferedMoveNeverChangesWhatTheRowReads() throws {
        let values: [AttributeMapping] = [
            AttributeMapping(), AttributeMapping(source: "a"), AttributeMapping(source: "b", reversed: true),
            AttributeMapping(sourceUnit: "bar", displayUnit: "psi"), AttributeMapping(reversed: false),
        ]
        let id = UUID()
        var offered = 0
        for own in values {
            for car in values {
                for all in values {
                    for target in [LogbookMappingPlace.car("Red"), .allSessions] {
                        let tables = [own, car, all].map { Table([Self.brake: $0]) }
                        let before = own.resolved(under: car).resolved(under: all)
                        guard
                            case .offered(let edits) = moved(
                                Self.brake, from: .session(id), own: tables[0], car: tables[1], all: tables[2],
                                to: target)
                        else { continue }
                        offered += 1
                        var rows: [LogbookMappingPlace: AttributeMapping] = [
                            .session(id): own, .car("Red"): car, .allSessions: all,
                        ]
                        for edit in edits { rows[edit.place] = try #require(edit.rows[Self.brake]) }
                        let after = [LogbookMappingPlace.session(id), .car("Red"), .allSessions]
                            .compactMap { rows[$0] }
                            .reduce(AttributeMapping()) { $0.resolved(under: $1) }
                        #expect(after == before)
                        // And by the Logbook's own measure (#931): the session is not due to be read again.
                        let changed = [LogbookMappingPlace.session(id), .car("Red"), .allSessions]
                            .map { Table([Self.brake: rows[$0] ?? AttributeMapping()]) }
                        #expect(Self.readingKey(changed) == Self.readingKey(tables))
                    }
                }
            }
        }
        #expect(offered > 50)
    }
}
