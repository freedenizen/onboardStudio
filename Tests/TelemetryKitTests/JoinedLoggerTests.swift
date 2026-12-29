import Foundation
import Testing

@testable import TelemetryKit

/// #936: a session takes from another logger the channels it lacks, and nothing it has.
@Suite("A session with another logger's channels (#936)")
struct JoinedLoggerTests {
    static func column(
        _ name: String, _ role: ChannelRole?, _ unit: TelemetryUnit = .none, _ value: (Int) -> Double
    ) -> RawColumn {
        RawColumn(name: name, unit: unit, suggestedRole: role, values: (0...100).map { value($0) })
    }

    static func table(_ columns: [RawColumn], from start: Double = 0) -> RawTable {
        RawTable(
            info: SessionInfo(sourceFormat: "test"), times: (0...100).map { start + Double($0) }, columns: columns)
    }

    /// A hundred seconds along a road, with revs.
    static let logger = SessionBuilder.build(
        table([
            column("lat", .latitude) { 45 + Double($0) * 0.0002 }, column("lon", .longitude) { _ in -122 },
            column("revs", .rpm, .rpm) { 3_000 + Double($0) },
        ]))

    /// An ECU's on its own clock: its second 0 is the logger's second 40, so it runs on past the logger's end.
    static func ecu(_ more: [RawColumn] = [], _ options: SessionBuilder.Options = .init()) -> TelemetrySession {
        SessionBuilder.build(
            table(
                [
                    column("revs", .rpm, .rpm) { 9_000 + Double($0) },
                    column("wheels", .speed, .metersPerSecond) { _ in 99 },
                    column("oil", .oilPressure, .none) { Double($0) },
                ] + more), options: options)
    }

    @Test func itsChannelsAreTakenWhereTheyLieAndNoneItHas() throws {
        var session = Self.logger
        session.join([(Self.ecu(), 40)])
        #expect(session.joinedRoles == [.oilPressure])
        let oil = try #require(session[.oilPressure])
        // The reading of the ECU's own second 10, and none from after the logger was switched off.
        #expect(oil.value(at: 50) == 10 && oil.firstTime == 40 && oil.lastTime == 100 && oil.lastValue == 60)
        #expect(session[.rpm] == Self.logger[.rpm] && session[.speed] == Self.logger[.speed])
        #expect(session.isDerivedFromPositions(.speed))
        #expect(session.timeRange == Self.logger.timeRange && session.laps == Self.logger.laps)
    }

    @Test func whereTheCarWasAndWhatTheAppWorksOutAreNeverTaken() {
        // Without a position, it lacks them all.
        var session = SessionBuilder.build(Self.table([Self.column("revs", .rpm) { Double($0) }]))
        let other = SessionBuilder.build(
            Self.table([
                Self.column("lat", .latitude) { 45 + Double($0) * 0.0002 },
                Self.column("lon", .longitude) { _ in -122 },
                Self.column("lap", .lap) { Double($0 / 50) }, Self.column("throttle", .throttle) { Double($0) },
            ]))
        #expect(other[.speed] != nil && other[.distance] != nil && other[.gpsRate] != nil)
        session.join([(other, 0)])
        #expect(session.joinedRoles == [.throttle] && Set(session.channels.keys) == [.rpm, .throttle])
    }

    @Test func ofTwoLoggersTheFirstGivesAChannelBothHave() {
        let other = SessionBuilder.build(
            Self.table([
                Self.column("oil", .oilPressure) { _ in 7 }, Self.column("water", .coolantTemperature) { _ in 90 },
            ]))
        var session = Self.logger
        session.join([(Self.ecu(), 0), (other, 0)])
        #expect(session[.oilPressure]?.maxValue == 100 && session[.coolantTemperature]?.maxValue == 90)
    }

    @Test(arguments: [200.0, -200, .nan, .infinity]) func aFileFromAnotherTimeAddsNothing(offset: Double) {
        var session = Self.logger
        session.join([(Self.ecu(), offset)])
        #expect(session.joinedRoles.isEmpty && session.channels == Self.logger.channels)
    }

    // MARK: - What is worked out from them

    @Test func aCalculatedFieldReadsAJoinedChannelAndTheOthersStay() throws {
        let fields = [
            CalculatedField(name: "bar", expression: "oilPressure / 10"),
            CalculatedField(name: "twice", expression: "[aux:bar] * 2"),
            CalculatedField(name: "krpm", expression: "rpm / 1000"),
        ]
        var options = SessionBuilder.Options()
        options.calculatedFields = fields
        var session = SessionBuilder.build(
            Self.table([Self.column("revs", .rpm) { Double($0) * 100 }]), options: options)
        let before = session
        #expect(session[.aux("bar")] == nil && session[.aux("twice")] == nil)
        session.join([(Self.ecu(), 0)], fields: fields)
        #expect(session[.aux("bar")]?.value(at: 50) == 5 && session[.aux("twice")]?.value(at: 50) == 10)
        #expect(session[.aux("krpm")] == before[.aux("krpm")])
        #expect(session.rolesBeforeFields.contains(.oilPressure))
    }

    // MARK: - The mapping, whose rows name columns of either file

    @Test func aRowNamingAColumnOfTheOtherFileSaysNothingOfThisOne() {
        var options = SessionBuilder.Options()
        options.sourceColumns = [.oilPressure: "analog 3", .brake: "PEDAL"]
        options.sourceUnits = [.oilPressure: .custom("furlongs")]
        options.reversedRoles = [.oilPressure]
        let pedal = Self.column("pedal", nil) { Double($0) }
        // As a session's own file is read: the attribute waits for its column.
        #expect(Self.ecu([pedal], options)[.oilPressure] == nil)
        options.isOtherLogger = true
        let read = Self.ecu([pedal], options)
        #expect(read[.oilPressure]?.maxValue == 100 && read.recordedUnit(of: .oilPressure) != .custom("furlongs"))
        #expect(read[.brake]?.maxValue == 100)
        var session = Self.logger
        session.join([(read, 0)])
        #expect(session.mappedByUser == [.brake])
    }

    // MARK: - A lap it covers in part

    @Test func aLapTheOtherLoggerDidNotSeeWholeIsReadWithoutIt() throws {
        var session = Self.logger
        session.join([(SessionBuilder.build(Self.table([Self.column("brake", .brake) { Double($0) }])), 40)])
        func profile(_ start: Double, _ end: Double) -> LapProfile? {
            LapProfile(window: .init(start: start, end: end), in: session, label: "")
        }
        #expect(try #require(profile(50, 90)).has(.brake) && #require(profile(50, 90)).has(.rpm))
        // Before 40 its first reading would be held, as if the driver had been on the brake.
        #expect(try #require(profile(20, 90)).has(.brake) == false && #require(profile(20, 90)).has(.rpm))
        // The session's own channel is held, as it always was.
        var short = Self.logger
        short.add(Channel(role: .brake, name: "brake", unit: .none, times: [40, 100], values: [1, 2]))
        #expect(try #require(LapProfile(window: .init(start: 20, end: 90), in: short, label: "")).has(.brake))
    }
}

extension Channel {
    fileprivate var lastValue: Double? { values.last }
}
