import Foundation
import Testing

@testable import ProjectModel

/// #936: which other loggers a session is read with is part of its reading, and of no kept figure.
@Suite("A session is read with the loggers lined up with it (#936)")
struct LoggerReadingTests {
    typealias Loggers = LoggerLineUpTests

    static let mappings = LogbookMappings(allSessions: .init(), processing: .init(), cars: [])

    static func session(_ further: LogbookEntry.SourceFile...) -> LogbookEntry { Loggers.session(further) }

    @Test func onlyThoseLinedUpAreInTheReading() {
        let (ecu, other) = (Loggers.source("ecu.csv", Loggers.byRPM), Loggers.source("can.csv"))
        #expect(Self.mappings.reading(for: Self.session(other, ecu)).loggers == [ecu])
        // Kept as every session before #936 has it: the reading is the one of the build before.
        #expect(Self.mappings.reading(for: Self.session(other)) == .asInTheFile)
        #expect(Self.mappings.reading(for: Self.session(ecu)).withoutLoggers == .asInTheFile)
    }

    @Test func eachIsAnotherSessionInMemoryAndNoFigureIsDue() {
        let (ecu, can) = (Loggers.source("ecu.csv", Loggers.byRPM), Loggers.source("can.csv", Loggers.byRPM))
        var moved = ecu
        moved.lineUp?.offset = 17.6
        let sessions = [
            Self.session(), Self.session(ecu), Self.session(moved), Self.session(can), Self.session(ecu, can),
            Self.session(can, ecu),
        ]
        let keys = Self.mappings.readingKeys(of: sessions)
        #expect(Set(keys.values).count == sessions.count, "one car's sessions have not one reading between them")
        for session in sessions { #expect(keys[session.id] == Self.mappings.reading(for: session).key) }
        #expect(Set(Self.mappings.figuresKeys(of: sessions).values) == [""])
        #expect(Self.mappings.due(in: sessions).isEmpty)
        // How it was lined up is nothing the session is read with.
        var byHand = ecu
        byHand.lineUp?.origin = .byHand
        #expect(Self.mappings.reading(for: Self.session(byHand)).key == Self.mappings.reading(for: sessions[1]).key)
    }

    @Test func liningOneUpReachesTheSessionAndSoDoesUndo() throws {
        let kept = try Loggers.Kept()
        defer { kept.forget() }
        var readings = LogbookReadings()
        func reached() -> Set<UUID> { readings.reached(in: kept.logbook.entries(), by: Self.mappings) }
        #expect(reached().isEmpty)
        let change = try kept.step { try kept.lineUp(as: Loggers.byRPM) }
        #expect(reached() == [kept.id])
        #expect(reached().isEmpty)
        try kept.logbook.apply(change.reversed)
        #expect(reached() == [kept.id])
    }

    /// The Attributes window reads its columns again when a logger is lined up, or taken off.
    @Test func theAttributesWindowReadsTheLoggersToo() {
        let (ecu, can) = (Loggers.source("ecu.csv", Loggers.byRPM), Loggers.source("can.csv"))
        var session = Self.session()
        func request() -> AttributeSampleRequest { AttributeSampleRequest([session], mappings: Self.mappings) }
        let alone = request()
        #expect(session.otherLoggersRead == nil)
        session.furtherFiles = [can]
        #expect(request() == alone, "not lined up, so not read")
        #expect(session.otherLoggersRead == "Its other logger’s file is not lined up with it, so it is not read.")
        session.furtherFiles = [can, ecu]
        #expect(request() != alone)
        #expect(
            session.otherLoggersRead
                == "Of its other loggers, only the files that are lined up with it are read with it.")
        session.furtherFiles = [ecu]
        #expect(session.otherLoggersRead == "Its other logger’s file is read with it.")
    }
}
