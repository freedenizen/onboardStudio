import Foundation
import Testing

@testable import TelemetryKit

/// #789: which channel with no name behaves like the RPM, the throttle, the brake or the gear, so
/// the column menu offers it first. A range alone does not tell an engine speed from a brake
/// pressure in the thousands; how each moves with the car does.
@Suite("Likely channels (#789)")
struct LikelyChannelTests {
    /// Two minutes of laps at 10 Hz: through four gears up to speed, then hard on the brakes.
    struct Drive {
        var times: [Double] = []
        var speed: [Double] = []
        var gear: [Double] = []
        var rpm: [Double] = []
        var brakePressure: [Double] = []
        var throttle: [Double] = []
        var oilTemperature: [Double] = []

        init() {
            let ratios = [0, 300.0, 210, 160, 130]
            for index in 0..<1200 {
                let time = Double(index) / 10
                let phase = time.truncatingRemainder(dividingBy: 12)
                // Eight seconds gathering speed from 12 to 44 m/s, four losing it again.
                let accelerating = phase < 8
                let speed = accelerating ? 12 + phase * 4 : 44 - (phase - 8) * 8
                let gear = speed < 20 ? 1 : speed < 28 ? 2 : speed < 36 ? 3 : 4
                times.append(time)
                self.speed.append(speed)
                self.gear.append(Double(gear))
                rpm.append((speed * ratios[gear]).rounded())
                // A pressure in the logger's numbers, nought off the brake and in the thousands
                // on it: the same shape of range as the engine speed.
                brakePressure.append(accelerating ? 0 : 6000 + (phase - 8) * 1500)
                throttle.append(accelerating ? 100 : 0)
                oilTemperature.append(95 + sin(time / 20) * 4)
            }
        }

        func session(speed hasSpeed: Bool = true) -> TelemetrySession {
            func channel(_ id: String, _ values: [Double]) -> Channel {
                Channel(role: .canbus(id), name: "canbus_\(id)", unit: .none, times: times, values: values)
            }
            var channels = [
                // The brake pressure first, where a reader of the range alone would stop.
                channel("66569", brakePressure),
                channel("10024", rpm),
                channel("10025", throttle),
                channel("1004", gear),
                channel("10066", oilTemperature),
            ]
            if hasSpeed {
                channels.append(
                    Channel(role: .speed, name: "speed", unit: .metersPerSecond, times: times, values: speed))
            }
            return TelemetrySession(info: SessionInfo(sourceFormat: "synthetic"), channels: channels)
        }
    }

    @Test func theEngineSpeedWinsOverABrakePressureInTheThousands() throws {
        let drive = Drive()
        // Both read in the thousands, which is all the range rule of thumb can see.
        #expect(try #require(drive.brakePressure.max()) > 1000 && drive.rpm.max() ?? 0 > 1000)
        #expect(UnnamedChannels.likely(for: .rpm, in: drive.session()) == ["canbus_10024"])
    }

    @Test func eachAttributeGetsTheChannelThatBehavesLikeIt() {
        let likely = UnnamedChannels.likely(in: Drive().session())
        #expect(likely[.throttle] == ["canbus_10025"])
        #expect(likely[.brake] == ["canbus_66569"])
        #expect(likely[.brakePressureFront] == ["canbus_66569"])
        #expect(likely[.gear] == ["canbus_1004"])
        #expect(likely[.oilTemperature] == nil, "only the attributes a behaviour tells apart are ranked")
        #expect(likely.values.allSatisfy { !$0.contains("canbus_10066") }, "a temperature is none of them")
    }

    /// #894: the brake offered three columns, each with its range and rate and nothing else; each
    /// now says how it goes with the car slowing and how much of the time it is at rest.
    @Test func eachLikelyColumnSaysWhyItIsLikely() throws {
        let drive = Drive()
        let base = drive.session()
        // A rear pressure that comes on a second into the braking, and a brake switch on for its
        // last second only: three columns for the brake, told apart by their words.
        let rear = drive.times.map { time -> Double in
            let phase = time.truncatingRemainder(dividingBy: 12)
            return phase >= 9 ? 3000 + (phase - 9) * 900 : 0
        }
        let light = drive.times.map { $0.truncatingRemainder(dividingBy: 12) >= 11 ? 1.0 : 0 }
        let session = TelemetrySession(
            info: base.info,
            channels: base.orderedChannels + [
                Channel(role: .canbus("66570"), name: "canbus_66570", unit: .none, times: drive.times, values: rear),
                Channel(role: .canbus("66571"), name: "canbus_66571", unit: .none, times: drive.times, values: light),
            ])
        let measured = UnnamedChannels.likelyColumns(in: session)
        let brake = try #require(measured.columns[.brake])
        #expect(Set(brake) == ["canbus_66569", "canbus_66570", "canbus_66571"])
        let notes = try #require(measured.notes[.brake])
        #expect(notes["canbus_66569"] == "goes with the car slowing closely · at rest 67% of the time moving")
        #expect(Set(brake.compactMap { notes[$0] }).count == 3, "three columns, three different notes")
        #expect(notes.values.allSatisfy { $0.hasPrefix("goes with the car slowing") })
        #expect(measured.notes[.rpm]?["canbus_10024"]?.hasPrefix("rises and falls with the road speed") == true)
        #expect(measured.notes[.rpm]?["canbus_10024"]?.contains("at nought") == true)
        #expect(measured.notes[.gear]?["canbus_1004"]?.hasPrefix("4 steps, rising with the road speed") == true)
        #expect(measured.notes[.throttle]?["canbus_10025"]?.hasPrefix("goes with the car gathering speed") == true)
        #expect(measured.columns == UnnamedChannels.likely(in: session), "the same order as before")
    }

    @Test func withoutASpeedNothingIsGuessed() {
        #expect(UnnamedChannels.likely(in: Drive().session(speed: false)).isEmpty)
    }

    /// Every threshold is a parameter: the same channel is or is not likely as they say.
    @Test func theThresholdsAreParameters() {
        var strict = UnnamedChannels.LikelyThresholds()
        strict.rpmSpeedCorrelation = 0.999
        #expect(UnnamedChannels.likely(for: .rpm, in: Drive().session(), thresholds: strict).isEmpty)

        var lowTop = UnnamedChannels.LikelyThresholds()
        lowTop.rpmTop = 1500...5000
        #expect(UnnamedChannels.likely(for: .rpm, in: Drive().session(), thresholds: lowTop).isEmpty)
    }

    /// An engine never reads nought at speed: a channel in the thousands that follows the speed
    /// but drops to nought while moving is not the engine speed.
    @Test func aChannelAtNoughtWhileMovingIsNotTheEngine() {
        let drive = Drive()
        let gappy = drive.rpm.enumerated().map { $0.offset.isMultiple(of: 3) ? 0 : $0.element }
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .canbus("7"), name: "canbus_7", unit: .none, times: drive.times, values: gappy),
                Channel(role: .speed, name: "speed", unit: .metersPerSecond, times: drive.times, values: drive.speed),
            ])
        #expect(UnnamedChannels.likely(for: .rpm, in: session).isEmpty)
    }

    @Test func aNamedChannelIsNeverOffered() {
        let drive = Drive()
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .rpm, name: "rpm", unit: .none, times: drive.times, values: drive.rpm),
                Channel(role: .speed, name: "speed", unit: .metersPerSecond, times: drive.times, values: drive.speed),
            ])
        #expect(UnnamedChannels.likely(in: session).isEmpty)
    }
}
