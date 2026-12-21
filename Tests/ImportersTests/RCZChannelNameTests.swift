import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// #921: a RaceChrono archive's vehicle channels come in under the names its CSV export gives them.
/// The archive has no names, but a channel's id is RaceChrono's own number for it.
@Suite("RaceChrono archive channel names (#921)")
struct RCZChannelNameTests {
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/.archives/named-channels.rcz")

    func table() throws -> RawTable { try RCZImporter().importFile(at: Self.fixture) }

    func session(_ options: SessionBuilder.Options = .init()) throws -> TelemetrySession {
        try RCZImporter().importSession(at: Self.fixture, options: options)
    }

    static func id(_ type: Int, position: Int = 0, number: Int = 0) -> Int {
        type + (position << 15) + (number << 20)
    }

    // MARK: - The id

    @Test func anIDIsATypeAPositionAndANumber() throws {
        let plain = try #require(RaceChronoChannelID(10024))
        #expect((plain.type, plain.position, plain.number) == (10024, 0, 0))
        let all = try #require(RaceChronoChannelID(Self.id(1033, position: 2, number: 3)))
        #expect((all.type, all.position, all.number) == (1033, 2, 3))
        let widest = try #require(RaceChronoChannelID(Self.id(0x7FFF, position: 31, number: 1)))
        #expect((widest.type, widest.position, widest.number) == (0x7FFF, 31, 1))
        #expect(RaceChronoChannelID(0) == nil && RaceChronoChannelID(-10024) == nil)
        #expect(RaceChronoChannelID(.max) != nil, "a number no logger wrote is read, not trapped on")
    }

    @Test(arguments: [
        (4, "speed"), (1001, "steering_angle"), (1002, "brake_pos"), (1004, "gear"), (1033, "brake_pressure"),
        (5000, "analog"), (10024, "rpm"), (10025, "throttle_pos"), (10026, "coolant_temp"), (10029, "intake_temp"),
        (10031, "air_temp"), (10040, "vehicle_standards"), (10065, "relative_throttle_pos"),
        (10066, "engine_oil_temp"),
    ])
    func aKnownTypeHasItsCSVName(type: Int, name: String) {
        #expect(RaceChronoChannelTypes.column(for: type)?.name == name)
        #expect(RaceChronoChannelTypes.known.count == 14, "a type added has a row here too")
    }

    @Test func aPositionAndANumberAreAddedToTheName() {
        func name(_ id: Int) -> String? { RaceChronoChannelTypes.column(for: id)?.name }
        #expect(name(Self.id(1033, position: 1)) == "brake_pressure_rear")
        #expect(name(Self.id(1033, position: 2)) == "brake_pressure_front")
        #expect(name(Self.id(5000, number: 1)) == "analog_1")
        #expect(name(Self.id(5000, number: 2)) == "analog_2")
        #expect(name(Self.id(1033, position: 2, number: 2)) == "brake_pressure_front_2")
    }

    /// Nothing is guessed: `coolant_temp` for one at an unknown place would pass for the engine's.
    @Test func anUnknownTypeOrPositionHasNoName() {
        #expect(RaceChronoChannelTypes.column(for: 29001) == nil)
        for position in 3...31 {
            #expect(RaceChronoChannelTypes.column(for: Self.id(10026, position: position)) == nil)
        }
    }

    // MARK: - As the CSV importer has them

    /// The two importers cannot drift: every named channel is what the CSV importer makes of that
    /// column from that source.
    @Test(arguments: [(12, "canbus"), (5, "obd")])
    func aNamedChannelIsWhatTheCSVImporterMakesOfTheColumn(deviceType: Int, source: String) throws {
        for (type, known) in RaceChronoChannelTypes.known {
            for id in [type, Self.id(type, position: 2), Self.id(type, number: 1)] {
                let name = try #require(RaceChronoChannelTypes.column(for: id)).name
                let meaning = RCZImporter.vehicleMeaning(deviceType: deviceType, id: id)
                let csv = RaceChronoCSVImporter.mapping(
                    for: name, unitText: known.unitText, source: "200: \(source)")
                #expect(meaning.name == name)
                #expect(meaning.role == csv.role && meaning.unit == csv.unit, "\(name)")
                #expect(meaning.interpolation == csv.interpolation, "\(name)")
                if case .custom(let text) = meaning.unit { Issue.record("\(name) has a unit nobody knows: \(text)") }
            }
        }
    }

    @Test func theAttributesTheFileNamesHaveTheirData() throws {
        let session = try session()
        let rpm = try #require(session[.rpm])
        #expect(rpm.unit == .rpm && rpm.values.first == 4100, "the CAN bus's, which comes first")
        let gear = try #require(session[.gear])
        #expect(gear.interpolation == .step && gear.unit == .count)
        #expect(session[.throttle]?.unit == .percent, "the OBD-II reader's")
        #expect(session[.canbus("brake_pressure_front")]?.unit == .kilopascal)
        #expect(session[.canbus("brake_pressure_front")]?.maxValue == 2250)
        #expect(session[.canbus("brake_pressure_rear")]?.maxValue == 1350)
        for number in 1...3 { #expect(session[.canbus("analog_\(number)")]?.values.first == Double(number)) }
        #expect(session[.obd("coolant_temp")]?.unit == .celsius)
    }

    /// The car's own speed is a channel of the car's; the GPS's is the speed, though the CAN bus
    /// comes first in the zip. A mapping that names `speed` reads the first column of that name.
    @Test func aVehicleSpeedDoesNotDisplaceTheGPSs() throws {
        let table = try table()
        let speeds = table.columns.filter { $0.name == "speed" }
        #expect(speeds.map(\.source) == ["100: gps", "200: canbus"])
        #expect(speeds.map(\.suggestedRole) == [.speed, .canbus("speed")])
        let session = try session()
        #expect(session[.speed]?.count == 40, "the GPS's rate")
        #expect(session[.canbus("speed")]?.count == 16)
        #expect(SourceColumnList.repeats(in: session)["speed"] == "2 columns: gps, canbus · the first is read")

        var options = SessionBuilder.Options()
        options.sourceColumns = [.speed: "speed"]
        #expect(try self.session(options)[.speed]?.count == 40)
    }

    /// Two devices can each have an RPM; the second is kept beside the first, as the CSV's is.
    @Test func aNameTwoDevicesGiveIsKeptTwice() throws {
        let session = try session()
        #expect(session[.aux("rpm (201: obd)")]?.values.first == 4110)
        #expect(session.importReport.columns.filter { $0.name == "rpm" }.map(\.source) == ["200: canbus", "201: obd"])
    }

    @Test func aDeviceThatIsNeitherHasTheNamesAndNoAttribute() throws {
        let session = try session()
        #expect(session[.aux("engine_oil_temp")]?.unit == .celsius)
        #expect(session[.aux("channel_29003")] != nil, "a type not known is as it was")
        let rpm = RCZImporter.vehicleMeaning(deviceType: 7, id: 10024)
        #expect(rpm.name == "rpm" && rpm.role == .aux("rpm") && rpm.unit == .rpm)
        #expect(RCZImporter.vehicleMeaning(deviceType: 7, id: 1004).interpolation == .step)
    }

    // MARK: - Still numbers

    @Test func aChannelNotKnownKeepsItsNumber() throws {
        let session = try session()
        #expect(session[.canbus("29001")]?.name == "canbus_29001")
        #expect(session[.canbus("\(Self.id(10026, position: 3))")] != nil, "a coolant temperature at no known place")
        let obd = Self.id(29002, number: 2)
        #expect(session[.obd("\(obd)")]?.name == "obd_\(obd)")
        #expect(UnnamedChannels.isUnnamed(.obd("\(obd)")))
        #expect(!UnnamedChannels.isUnnamed(.obd("coolant_temp")) && !UnnamedChannels.isUnnamed(.obd("")))
        // Six on the CAN bus and one on the OBD-II reader.
        #expect(UnnamedChannels.count(in: session) == 7)
        #expect(UnnamedChannels.notice(for: session)?.hasPrefix("7 channels have no name in this file") == true)
    }

    /// The menu says what the number does, so four of a type at four places read as a set.
    @Test func theMenuSaysWhatANumberSays() throws {
        let locale = Locale(identifier: "en_US")
        let details = SourceColumnList.details(in: try session(), locale: locale)
        for position in 3...6 {
            let low = position * 10
            #expect(
                details["canbus_\(Self.id(29050, position: position))"]
                    == "\(low) to \(low + 15) · 10 Hz · type 29050, position \(position)")
        }
        #expect(details["obd_\(Self.id(29002, number: 2))"]?.hasSuffix("Hz · type 29002, number 2") == true)
        #expect(details["canbus_\(Self.id(10026, position: 3))"]?.hasSuffix("type 10026, position 3") == true)
        #expect(details["canbus_29001"] == "10 to 25 · 10 Hz", "nothing to say but the number itself")
        #expect(details["rpm"]?.contains("type") == false)
        #expect(RaceChronoChannelID(Self.id(29033, position: 2, number: 4))?.detail == "type 29033, front, number 4")

        var other = try session()
        other.info.sourceFormat = "Another logger"
        #expect(UnnamedChannels.numberDetails(in: other).isEmpty, "only RaceChrono's numbers are put together so")
    }

    /// The archive says which channel is the RPM, so no numbered one is offered as most likely it.
    @Test func anAttributeTheFileNamesIsNotGuessedAt() throws {
        let numbered = try RCZImporter().importSession(
            at: Self.fixture.deletingLastPathComponent().deletingLastPathComponent().appending(path: "session.rcz"))
        #expect(UnnamedChannels.likely(for: .rpm, in: numbered) == ["canbus_29001"])
        var named = numbered
        named.add(Channel(role: .rpm, name: "rpm", unit: .rpm, times: [0, 1], values: [900, 6000]))
        #expect(UnnamedChannels.likely(for: .rpm, in: named).isEmpty)
        named.mappedByUser = [.rpm]
        #expect(UnnamedChannels.likely(for: .rpm, in: named) == ["canbus_29001"], "mapped by hand, to be changed")
    }

    // MARK: - As earlier builds read them

    /// What the build before #921 made of the fixture, column by column.
    @Test func aProjectSavedBeforeReadsThemAllByNumber() throws {
        var options = SessionBuilder.Options()
        options.legacyNumberedChannels = true
        let table = RCZImporter().table(try table(), readWith: options)
        let can = [
            4, 1004, 10024, Self.id(1033, position: 1), Self.id(1033, position: 2), Self.id(5000, number: 1),
            Self.id(5000, number: 2), Self.id(5000, number: 3), 29001,
        ]
        #expect(table.columns.prefix(can.count).map(\.name) == can.map { "canbus_\($0)" }, "the zip's order")
        #expect(table.columns.prefix(can.count).map(\.suggestedRole) == can.map { .canbus("\($0)") })
        let others = [10024, 10025, 10026, Self.id(29002, number: 2), 10066, 29003]
        #expect(table.columns.suffix(others.count).map(\.name) == others.map { "channel_\($0)" })
        #expect(table.columns.suffix(others.count).map(\.suggestedRole) == others.map { .aux("channel_\($0)") })
        #expect(table.columns.allSatisfy { $0.source == nil && $0.interpolation == .linear && $0.earlier == nil })
        #expect(table.columns.filter { $0.name.contains("_1") }.allSatisfy { $0.unit == .none })

        let session = try session(options)
        #expect(session[.rpm] == nil && session[.throttle] == nil && session[.gear] == nil)
        #expect(session[.canbus("10024")]?.values.first == 4100)
        #expect(session[.speed]?.count == 40 && session.earlierRoles.isEmpty)
        // The next reader of the same file, whose table is shared, has the names.
        #expect(try self.session()[.rpm] != nil)
    }

    /// A mapping or an object kept outside a project — in Settings, in a template — was made when
    /// the column was a number, and goes on finding it.
    @Test func theOldNumberStillFindsAChannelThatHasAName() throws {
        var options = SessionBuilder.Options()
        options.sourceColumns = [
            .oilTemperature: "channel_10066", .brakePressureFront: "canbus_\(Self.id(1033, position: 2))",
        ]
        let mapped = try session(options)
        #expect(mapped[.oilTemperature]?.name == "engine_oil_temp")
        #expect(mapped[.brakePressureFront]?.name == "brake_pressure_front")
        #expect(mapped[.canbus("\(Self.id(1033, position: 2))")]?.maxValue == 2250)

        let session = try session()
        #expect(session[.canbus("10024")]?.name == "rpm")
        #expect(session[.aux("channel_10025")]?.name == "throttle_pos")
        #expect(session[.aux("channel_\(Self.id(29002, number: 2))")] != nil, "renamed, though still a number")
        #expect(!session.channels.keys.contains(.canbus("10024")), "found, not listed twice")
        #expect(TelemetrySampler(session: session).sample(at: 0)[.canbus("10024")] == 4100)
        #expect(session[.canbus("29050")] == nil, "a number the file has not got finds nothing")
    }

    /// The name the column has now comes first: one mapping by each name is not a tie.
    @Test func theNameItHasNowOutranksTheOldNumber() throws {
        var options = SessionBuilder.Options()
        options.roleOverrides = ["canbus_10024": .engineLoad, "rpm": .rpm]
        #expect(try session(options)[.rpm]?.name == "rpm")
        #expect(try session(options)[.engineLoad] == nil)
    }
}
