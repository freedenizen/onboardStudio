import Foundation
import Testing

@testable import TelemetryKit

/// #865: Line Up with offered *By GPS accuracy* and *By Grip used* beside the speed and the G.
/// What the app works out itself and what describes the GPS receiver rather than the car cannot
/// place one file against another, and they are left out as a class, not by name.
@Suite("What a file can be lined up by (#865)")
struct DataAlignmentRolesTests {
    /// Every role there is: the standard ones and one of each the file names itself.
    static let roles = ChannelRole.standardRoles + [.obd("Coolant"), .canbus("front_brake"), .aux("Oil temp")]

    @Test func everyDerivedAndReceiverRoleIsLeftOut() {
        for role in Self.roles where role.origin != .recorded {
            #expect(DataAlignment.excludes(role), "\(role) is offered to line up by")
        }
        // The two the review met, and the rest of each class.
        for role: ChannelRole in [.gripUsed, .lapDelta, .speedDelta, .projectedLap] {
            #expect(role.origin == .derived)
        }
        for role: ChannelRole in [.accuracy, .gpsRate, .gpsUpdate, .gpsDelay] {
            #expect(role.origin == .receiver)
        }
    }

    @Test func whatALoggerRecordsOfTheCarIsOffered() {
        let offered = Self.roles.filter { !DataAlignment.excludes($0) }
        // The clock, the lap and the position are recorded, but mislead.
        for role: ChannelRole in [.time, .lap, .latitude, .longitude, .distance] {
            #expect(!offered.contains(role))
        }
        for role in DataAlignment.preferredRoles { #expect(offered.contains(role)) }
        for role: ChannelRole in [.obd("Coolant"), .canbus("front_brake"), .aux("Oil temp"), .oilPressure] {
            #expect(offered.contains(role))
        }
        // Everything else left out is derived or describes the receiver.
        let leftOut = Self.roles.filter { DataAlignment.excludes($0) && !DataAlignment.structural.contains($0) }
        #expect(leftOut.allSatisfy { $0.origin != .recorded })
    }

    /// Two loggers that both carry revs, the GPS accuracy and the grip used, each varying enough
    /// to pass `canPlace`: only the revs are offered.
    @Test func sharedReceiverAndDerivedChannelsAreNotOffered() {
        func session(shift: Double) -> TelemetrySession {
            let times = Array(stride(from: 0.0, to: 200, by: 0.1))
            func column(_ role: ChannelRole, _ value: (Double) -> Double) -> RawColumn {
                RawColumn(
                    name: role.identifier, unit: .none, suggestedRole: role, values: times.map { value($0 + shift) })
            }
            let table = RawTable(
                info: SessionInfo(sourceFormat: "test"), times: times,
                columns: [
                    column(.rpm, DataAlignmentTests.rpm),
                    column(.accuracy) { 2 + sin($0 / 2.3) + 0.5 * sin($0 / 0.7) },
                    column(.gripUsed) { 50 + 30 * sin($0 / 1.9) + 10 * sin($0 / 0.41) },
                ])
            return SessionBuilder.build(table)
        }
        let reference = session(shift: 0)
        let other = session(shift: 20)
        #expect(reference[.accuracy] != nil && other[.gripUsed] != nil)
        #expect(DataAlignment.sharedRoles(reference, other) == [.rpm])
    }
}
