import Foundation
import Testing

@testable import TelemetryKit

/// #817: which of a logger's own accelerometer axes is Lateral G and which Longitudinal G, read
/// against what the GPS says the car did. Invented numbers throughout.
@Suite("Likely accelerometer axes (#817)")
struct LikelyAxesTests {
    /// Five minutes at 10 Hz. The speed rises and falls on a 20-second cycle and the car turns on
    /// a 13-second one, so braking and cornering do not happen together. Three axes, mounted with
    /// the first along the car, the second across it the other way round (left positive), and the
    /// third up, carrying gravity.
    struct Drive {
        var times: [Double] = []
        var speed: [Double] = []
        var heading: [Double] = []
        var along: [Double] = []
        var acrossReversed: [Double] = []
        var up: [Double] = []

        init(length: Int = 3000) {
            let gravity = 9.80665
            var bearing = 90.0
            for index in 0..<length {
                let time = Double(index) / 10
                let speed = 30 + 10 * sin(2 * .pi * time / 20)
                let acceleration = 10 * 2 * .pi / 20 * cos(2 * .pi * time / 20)
                let yaw = 15 * sin(2 * .pi * time / 13)  // degrees a second, right turn positive
                bearing = (bearing + yaw / 10).truncatingRemainder(dividingBy: 360)
                if bearing < 0 { bearing += 360 }
                // A little vibration on each axis, as a logger bolted to a car has.
                let shake = 0.03 * sin(time * 37)
                times.append(time)
                self.speed.append(speed)
                heading.append(bearing)
                along.append(acceleration / gravity + shake)
                acrossReversed.append(-(speed * yaw * .pi / 180) / gravity + shake)
                up.append(1 + 0.05 * sin(time * 23))
            }
        }

        /// Named as no list of names would know them: the ranking goes by unit and behaviour.
        func session(heading hasHeading: Bool = true, speed hasSpeed: Bool = true) -> TelemetrySession {
            func axis(_ name: String, _ values: [Double]) -> Channel {
                Channel(role: .aux(name), name: name, unit: .gForce, times: times, values: values)
            }
            var channels = [axis("acc_up", up), axis("acc_side", acrossReversed), axis("acc_fore", along)]
            if hasSpeed {
                channels.append(
                    Channel(role: .speed, name: "speed", unit: .metersPerSecond, times: times, values: speed))
            }
            if hasHeading {
                channels.append(Channel(role: .heading, name: "heading", unit: .degrees, times: times, values: heading))
            }
            return TelemetrySession(info: SessionInfo(sourceFormat: "synthetic"), channels: channels)
        }
    }

    @Test func eachAttributeGetsTheAxisThatFollowsTheCar() throws {
        let likely = UnnamedChannels.likelyAxes(in: Drive().session())
        let lateral = try #require(likely[.lateralG]?.first)
        let longitudinal = try #require(likely[.longitudinalG]?.first)
        #expect(lateral.name == "acc_side")
        #expect(longitudinal.name == "acc_fore")
        #expect(lateral.agreement > 0.9 && longitudinal.agreement > 0.9)
        // Offered for the menu, in the same order, beside the RPM and the pedals.
        let columns = UnnamedChannels.likely(in: Drive().session())
        #expect(columns[.lateralG]?.first == "acc_side")
        #expect(columns[.longitudinalG]?.first == "acc_fore")
    }

    /// The review's case: the axis across the car counts a left turn positive. It is still the
    /// likeliest, and says it is reversed; the one along the car is not.
    @Test func anAxisTheOtherWayRoundIsOfferedReversed() throws {
        let likely = UnnamedChannels.likelyAxes(in: Drive().session())
        #expect(try #require(likely[.lateralG]?.first).reversed)
        #expect(try #require(likely[.longitudinalG]?.first).reversed == false)
    }

    @Test func theAxisGravityIsOnIsNeverOffered() {
        let likely = UnnamedChannels.likelyAxes(in: Drive().session())
        for role in UnnamedChannels.axisAttributes {
            #expect(likely[role]?.contains { $0.name == "acc_up" } != true, "gravity offered for \(role)")
        }
        let up = UnnamedChannels.AxisBehaviour(
            name: "up", mean: -0.98, spread: 0.05, longitudinalCorrelation: 0.9, lateralCorrelation: 0.9)
        #expect(UnnamedChannels.isGravity(up), "either sign: a logger mounted upside down")
        #expect(UnnamedChannels.rankAxes([up], for: .lateralG).isEmpty)
        // An axis near 1 g that moves as much as a cornering axis does is not gravity.
        let tilted = UnnamedChannels.AxisBehaviour(
            name: "tilted", mean: 0.9, spread: 0.6, longitudinalCorrelation: nil, lateralCorrelation: 0.8)
        #expect(!UnnamedChannels.isGravity(tilted))
    }

    /// An axis is never offered for an attribute it does not follow: across the car is not along it.
    @Test func eachAxisIsOfferedOnlyForWhatItFollows() {
        let likely = UnnamedChannels.likelyAxes(in: Drive().session())
        #expect(likely[.lateralG]?.contains { $0.name == "acc_fore" } != true)
        #expect(likely[.longitudinalG]?.contains { $0.name == "acc_side" } != true)
    }

    @Test func withoutTheGPSNothingIsGuessed() {
        #expect(UnnamedChannels.likelyAxes(in: Drive().session(speed: false)).isEmpty)
        let noHeading = UnnamedChannels.likelyAxes(in: Drive().session(heading: false))
        #expect(noHeading[.lateralG] == nil, "across the path needs the heading")
        #expect(noHeading[.longitudinalG]?.first?.name == "acc_fore")
    }

    /// An axis already read as an attribute, under its own name as well, is not offered again.
    @Test func anAxisAlreadyMappedIsNotACandidate() {
        let drive = Drive()
        var session = drive.session()
        session.add(
            Channel(
                role: .lateralG, name: "acc_side", unit: .gForce, times: drive.times,
                values: drive.acrossReversed.map { -$0 }))
        #expect(!UnnamedChannels.axisCandidates(in: session).contains { $0.name == "acc_side" })
        #expect(UnnamedChannels.axisCandidates(in: session).count == 2)
        // A channel that is not in g is not an accelerometer axis, whatever it is called.
        let named = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .aux("x_acc"), name: "x_acc", unit: .none, times: drive.times, values: drive.along)
            ])
        #expect(UnnamedChannels.axisCandidates(in: named).isEmpty)
    }

    @Test func theThresholdsAreParameters() {
        var strict = UnnamedChannels.LikelyThresholds()
        strict.axisCorrelation = 0.9999
        #expect(UnnamedChannels.likelyAxes(in: Drive().session(), thresholds: strict).isEmpty)
        var wideGravity = UnnamedChannels.LikelyThresholds()
        wideGravity.gravitySpread = 5
        wideGravity.gravityMean = 0...2
        #expect(UnnamedChannels.likelyAxes(in: Drive().session(), thresholds: wideGravity).isEmpty)
    }

    @Test func theMenuSaysHowEachFollowsTheCar() {
        let close = UnnamedChannels.AxisCandidate(name: "a", correlation: -0.93)
        #expect(UnnamedChannels.note(for: close, as: .lateralG) == "follows the car's cornering closely · reversed")
        let loose = UnnamedChannels.AxisCandidate(name: "b", correlation: 0.4)
        let looseNote = UnnamedChannels.note(for: loose, as: .longitudinalG)
        #expect(looseNote == "follows the car's braking and accelerating loosely")
        let plain = UnnamedChannels.AxisCandidate(name: "c", correlation: 0.6)
        #expect(UnnamedChannels.note(for: plain, as: .lateralG) == "follows the car's cornering")
    }

    /// The range beside each axis in the menu, as the numbered channels have.
    @Test func anAxisHasARange() {
        let drive = Drive(length: 100)
        let axis = Channel(role: .aux("acc_up"), name: "acc_up", unit: .gForce, times: drive.times, values: drive.up)
        #expect(UnnamedChannels.range(of: axis, locale: Locale(identifier: "en_US"))?.hasSuffix(" · 10 Hz") == true)
        let lateral = Channel(role: .lateralG, name: "lat", unit: .gForce, times: drive.times, values: drive.up)
        #expect(UnnamedChannels.range(of: lateral) == nil, "an attribute has a name")
    }
}

/// #817: the accelerometer advice stays until both G attributes are there.
@Suite("Raw accelerometer axes (#817)")
struct RawAxesTests {
    static let times = [0.0, 1, 2]

    func session(_ roles: [ChannelRole]) -> TelemetrySession {
        TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: roles.map {
                Channel(role: $0, name: $0.identifier, unit: .gForce, times: Self.times, values: [0, 0.1, 0.2])
            })
    }

    @Test func oneAxisMappedKeepsTheAdvice() {
        #expect(UnnamedChannels.hasOnlyRawAxes(session([.aux("x_acc"), .aux("y_acc"), .aux("z_acc")])))
        #expect(UnnamedChannels.hasOnlyRawAxes(session([.aux("x_acc"), .aux("y_acc"), .lateralG])))
        #expect(UnnamedChannels.hasOnlyRawAxes(session([.aux("x_acc"), .longitudinalG])))
        #expect(!UnnamedChannels.hasOnlyRawAxes(session([.aux("x_acc"), .lateralG, .longitudinalG])))
        #expect(!UnnamedChannels.hasOnlyRawAxes(session([.lateralG])), "no raw axes, no advice about them")
    }

    /// A camera's accelerometer is in g too, and gets no advice to map it: see `hasOnlyRawAxes`.
    @Test func aCamerasAccelerometerGetsNoAdvice() {
        #expect(!UnnamedChannels.hasOnlyRawAxes(session([.aux("accel_x"), .aux("accel_y"), .aux("accel_z")])))
    }
}

/// #817: an attribute read reversed is turned round for every reader of it.
@Suite("Reading an attribute reversed (#817)")
struct ReversedAttributeTests {
    func table() -> RawTable {
        RawTable(
            info: SessionInfo(sourceFormat: "test"), times: [0, 1, 2],
            columns: [
                RawColumn(name: "acc_side", unit: .gForce, suggestedRole: .aux("acc_side"), values: [0.5, -0.25, 0]),
                RawColumn(name: "acc_fore", unit: .gForce, suggestedRole: .aux("acc_fore"), values: [0.1, 0.2, 0.3]),
            ])
    }

    @Test func theAttributeIsTurnedAndTheColumnIsNot() throws {
        let session = SessionBuilder.build(
            table(),
            options: {
                var options = SessionBuilder.Options(sourceColumns: [.lateralG: "acc_side", .longitudinalG: "acc_fore"])
                options.reversedRoles = [.lateralG]
                return options
            }())
        #expect(try #require(session[.lateralG]).values == [-0.5, 0.25, 0])
        #expect(try #require(session[.lateralG]).values[2].sign == .plus, "no negative nought")
        #expect(try #require(session[.longitudinalG]).values == [0.1, 0.2, 0.3])
        // The column under its own name keeps its own sign.
        #expect(try #require(session[.aux("acc_side")]).values == [0.5, -0.25, 0])
    }

    @Test func nothingIsTurnedUnlessAsked() throws {
        let session = SessionBuilder.build(table(), options: .init(sourceColumns: [.lateralG: "acc_side"]))
        #expect(try #require(session[.lateralG]).values == [0.5, -0.25, 0])
    }
}
