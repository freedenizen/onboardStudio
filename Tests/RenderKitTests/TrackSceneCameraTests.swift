import Foundation
import SceneKit
import TelemetryKit
import Testing
import simd

@testable import RenderKit

/// A change of camera in Replay, to and from the view from above above all (#925).
@Suite("Track scene: a change of camera (#925)")
struct TrackSceneCameraTests {
    /// One change of camera to try: from one to the other with a lap followed or with none.
    struct Change: CustomTestStringConvertible, Sendable {
        let from: ReplayCamera
        let to: ReplayCamera
        let follows: Bool

        var testDescription: String { "\(from) to \(to), \(follows ? "a lap followed" : "nobody followed")" }

        static let aboves: [Change] = ReplayCamera.allCases.filter { $0 != .above }.flatMap { other in
            [true, false].flatMap { follows in
                [
                    Change(from: other, to: .above, follows: follows),
                    Change(from: .above, to: other, follows: follows),
                ]
            }
        }
        static let all: [Change] = ReplayCamera.allCases.flatMap { from in
            ReplayCamera.allCases.filter { $0 != from }.flatMap { to in
                [true, false].map { Change(from: from, to: to, follows: $0) }
            }
        }
    }

    /// What the camera shows after a call of `apply`.
    @MainActor struct Frame {
        let position: SIMD3<Float>
        let forward: SIMD3<Float>
        let up: SIMD3<Float>
        let isFlat: Bool
        let scale: Float
        let fieldOfView: Float
        /// Where the view from above looks: at the followed car, or at the middle of the circuit.
        let middle: SIMD3<Float>

        init(_ scene: TrackScene) throws {
            let lens = try #require(scene.cameraNode.camera)
            position = scene.cameraNode.simdPosition
            forward = scene.cameraNode.simdOrientation.act(SIMD3(0, 0, -1))
            up = scene.cameraNode.simdOrientation.act(SIMD3(0, 1, 0))
            isFlat = lens.usesOrthographicProjection
            scale = Float(lens.orthographicScale)
            fieldOfView = Float(lens.fieldOfView)
            if let followed = scene.followed {
                middle = try #require(scene.position(of: followed))
            } else {
                let points = scene.field.track.samples.map { SceneCoordinates.vector($0.position) }
                middle = (points.reduce(points[0], simd_min) + points.reduce(points[0], simd_max)) / 2
            }
        }

        /// Degrees from straight down.
        var tilt: Float { atan2(simd_length(SIMD2(forward.x, forward.z)), -forward.y) * 180 / .pi }

        /// Half the height of ground in the picture, `middle` in the middle of it.
        var halfHeight: Float { isFlat ? scale : simd_length(middle - position) * tan(fieldOfView * .pi / 360) }

        /// Degrees turned between this frame and `other`, whichever way.
        func turn(to other: Frame) -> Float {
            let along = simd_quatf(from: simd_normalize(forward), to: simd_normalize(other.forward))
            let roll = acos(min(1, max(-1, simd_dot(along.act(up), other.up))))
            return max(acos(min(1, max(-1, simd_dot(forward, other.forward)))), roll) * 180 / .pi
        }
    }

    static let second = 60

    @MainActor static func run(_ scene: TrackScene, steps: Int = second, time: Double = 2, plays: Bool = false) throws
        -> [Frame]
    {
        try (0..<steps).map { step in
            scene.apply(time: time + (plays ? Double(step) / 60 : 0), dt: 1.0 / 60)
            return try Frame(scene)
        }
    }

    @MainActor @Test(arguments: Change.aboves, [false, true])
    func theViewFromAboveIsNeverTilted(_ change: Change, plays: Bool) throws {
        let scene = TrackScene(field: try TrackSceneTests.field())
        let lap = change.follows ? scene.field.laps[0].id : nil
        scene.set(camera: change.from, following: lap)
        let before = try #require(try Self.run(scene, steps: 180).last)
        scene.set(camera: change.to, following: lap)
        // Drawn before the first `apply`: the lens has not changed without its pose.
        #expect(try Frame(scene).isFlat == before.isFlat)
        for _ in 0..<5 {
            scene.apply(time: 2, dt: 0)
            let held = try Frame(scene)
            #expect(!held.isFlat, "nothing between the two is flat")
            #expect(before.turn(to: held) < 0.5)
        }

        var last = before
        var switches = 0
        let frames = try Self.run(scene, steps: 180, plays: plays)
        // The new camera's own look, which goes on moving with the car once the change is over.
        let after = try #require(frames.dropFirst(40).map(\.forward.y).max())
        let highest = max(before.forward.y, after)
        for (step, frame) in frames.enumerated() {
            let place = Comment(rawValue: "step \(step)")
            if frame.isFlat { #expect(frame.tilt < 1, place) }
            #expect(frame.forward.y <= highest + 0.01, place)
            #expect(frame.up.y > 0, place)
            #expect(abs(simd_cross(frame.forward, frame.up).y) < 0.001, "the horizon is level at step \(step)")
            #expect(last.turn(to: frame) < 45, "turned \(last.turn(to: frame)) degrees at once at step \(step)")
            if frame.isFlat != last.isFlat {
                switches += 1
                let (flat, other) = frame.isFlat ? (frame, last) : (last, frame)
                #expect(abs(other.halfHeight / flat.scale - 1) < 0.02, place)
                #expect(other.tilt < 3, place)
            }
            last = frame
        }
        #expect(switches == 1)
        #expect(last.isFlat == (change.to == .above))
    }

    /// From one lap to the whole circuit and back, seen from above: flat all the way, the scale with it.
    @MainActor @Test func theViewFromAboveGoesFromALapToTheCircuitInOneMove() throws {
        let scene = TrackScene(field: try TrackSceneTests.field())
        let lap = scene.field.laps[0].id
        scene.set(camera: .above, following: lap)
        _ = try Self.run(scene)
        for wanted in [nil, lap] {
            let before = try Frame(scene)
            scene.set(camera: .above, following: wanted)
            let frames = try Self.run(scene)
            let after = try #require(frames.last)
            #expect(abs(after.scale - before.scale) > 20)
            var last = before
            for frame in frames {
                #expect(frame.isFlat && frame.tilt < 1)
                #expect(abs(frame.scale - last.scale) < 5, "from \(last.scale) to \(frame.scale) at once")
                #expect((frame.scale - last.scale) * (after.scale - before.scale) >= 0)
                last = frame
            }
        }
    }

    /// With Reduce Motion the next frame is the new camera's own, for every camera.
    @MainActor @Test(arguments: Change.all)
    func withReduceMotionTheCameraCuts(_ change: Change) throws {
        let scene = TrackScene(field: try TrackSceneTests.field())
        scene.blendsCameraChanges = false
        let lap = change.follows ? scene.field.laps[0].id : nil
        scene.set(camera: change.from, following: lap)
        _ = try Self.run(scene)
        scene.set(camera: change.to, following: lap)
        let first = try #require(try Self.run(scene, steps: 1).first)
        let settled = try #require(try Self.run(scene, steps: 600).last)
        #expect(simd_length(first.position - settled.position) < 0.01)
        #expect(first.turn(to: settled) < 0.1)
        #expect(first.isFlat == (change.to == .above) && settled.isFlat == first.isFlat)
        #expect(first.scale == settled.scale && first.fieldOfView == settled.fieldOfView)
    }

    /// Another camera chosen while the last is still on its way: it goes on from where it is.
    @MainActor @Test func aChangeInTheMiddleOfAChangeGoesOnFromThere() throws {
        let scene = TrackScene(field: try TrackSceneTests.field())
        let laps: [UUID?] = [scene.field.laps[0].id, nil, scene.field.laps[1].id]
        let cameras: [ReplayCamera] = [.above, .free, .above, .above, .trackside, .above, .inCar, .above, .chase]
        for (index, camera) in (cameras + cameras).enumerated() {
            let before = try Frame(scene)
            scene.set(camera: camera, following: laps[index % laps.count])
            scene.apply(time: 2, dt: 0)
            let held = try Frame(scene)
            #expect(before.turn(to: held) < 0.5)
            if held.isFlat == before.isFlat { #expect(simd_length(held.position - before.position) < 0.01) }
            for frame in try Self.run(scene, steps: 7 + index) where frame.isFlat { #expect(frame.tilt < 1) }
        }
    }

    /// A car's name is as large on either side of the change of lens.
    @MainActor @Test(arguments: [true, false])
    func theNamesDoNotChangeSizeWithTheLens(follows: Bool) throws {
        let scene = TrackScene(field: try TrackSceneTests.field())
        let lap = scene.field.laps[0].id
        let car = try #require(scene.scene.rootNode.childNode(withName: "car.\(lap.uuidString)", recursively: false))
        let label = try #require(car.childNodes.last)
        var last: (isFlat: Bool, size: Double) = (false, 0)
        scene.set(camera: .above, following: follows ? lap : nil)
        for _ in 0..<Self.second {
            scene.apply(time: 2, dt: 1.0 / 60)
            let now = (isFlat: try Frame(scene).isFlat, size: Double(label.scale.x))
            if now.isFlat, !last.isFlat { #expect(abs(now.size / last.size - 1) < 0.02) }
            last = now
        }
        #expect(last.isFlat)
    }

    /// Over a circuit so large that the camera has to go up kilometres for the same picture, the haze is
    /// what it was at the middle and the sides, less between them, and nothing is too far away to draw.
    @Test func theHazeIsTheSameFromTheHeightOfAPerspectiveView() {
        for scale in [Float(110), 600, 2_000, 5_000] {
            var above = ReplayView(from: SIMD3(0, 500, 0.5), to: .zero)
            above.scale = scale
            let view = above.inPerspective
            #expect(view.scale == nil && view.inPerspective == view)
            #expect(abs(view.distance * tan(view.fieldOfView * .pi / 360) / scale - 1) < 0.001)
            #expect(simd_length(view.labelEye - above.position) < 0.01 * view.distance / 500)
            #expect(abs(view.haze.limit - view.distance - (above.haze.limit - above.distance)) < 1)
            func haze(_ view: ReplayView, _ side: Float) -> Float {
                let away = simd_length(SIMD2(view.distance, side))
                return (away - view.haze.start) / (view.haze.end - view.haze.start)
            }
            for side in [0, 1.5 * scale] { #expect(abs(haze(view, side) - haze(above, side)) < 0.01) }
            for side in stride(from: Float(0), to: 1.5 * scale, by: scale / 10) where view.distance > above.distance {
                #expect(haze(view, side) <= haze(above, side) + 0.01)
            }
        }
    }

    /// The photo's ground is under the camera all the way, as it is when the camera has arrived (#918).
    @MainActor @Test func noCameraGoesThroughTheGroundOnItsWay() throws {
        let track = TerrainStandingTests.twoLegs()
        let ground = try TerrainStandingTests.ground(for: track)
        let scene = TrackScene(field: ReplayField(track: track, laps: []), ground: ground)
        scene.orbit.pitch = 0
        scene.orbit.distance = 20
        for yaw in stride(from: Float(0), to: 6.28, by: 1.6) {
            scene.orbit.yaw = yaw
            for camera in [ReplayCamera.free, .above, .free, .trackside, .free, .chase] {
                scene.set(camera: camera, following: nil)
                // Finding the ground in the mesh is slow, so not under every frame.
                for (step, frame) in try Self.run(scene, steps: 40).enumerated() where step % 4 == 1 {
                    let height = try TerrainStandingTests.drawn(ground, under: frame.position)
                    #expect(frame.position.y >= height + 0.99)
                }
            }
        }
    }
}

/// Where a camera ends up is where it did before #925.
@Suite("Track scene: a settled camera (#925)")
struct TrackSceneSettledCameraTests {
    struct Settled {
        let camera: ReplayCamera
        let position: SIMD3<Float>
        let forward: SIMD3<Float>
        let up: SIMD3<Float>
        var fieldOfView: Float = 60
    }

    /// The poses and lenses a second after a change to and from the view from above, as they were.
    static func settled(follows: Bool) -> (above: Settled, others: [Settled]) {
        let inCar = Settled(
            camera: .inCar, position: SIMD3(-18.217712, 6.2713203, 17.79345),
            forward: SIMD3(-0.7046164, 0, -0.70958847),
            up: SIMD3(0, 1, 0))
        let trackside = Settled(
            camera: .trackside, position: SIMD3(52.46479, 7, 0), forward: SIMD3(-0.9688099, -0.011392372, 0.2475442),
            up: SIMD3(-0.011037902, 0.99993527, 0.002819722), fieldOfView: 35)
        let freeForward = SIMD3<Float>(-0.4955204, -0.47942558, -0.72430015)
        let freeUp = SIMD3<Float>(-0.27070475, 0.8775826, -0.39568654)
        let above =
            follows
            ? Settled(
                camera: .above, position: SIMD3(-18.006327, 255.17133, 18.506327),
                forward: SIMD3(0, -0.99999803, -0.0020000339), up: SIMD3(0, 0.0020000339, -0.99999803))
            : Settled(
                camera: .above, position: SIMD3(0, 503, 0.5), forward: SIMD3(0, -0.9999994, -0.0009998977),
                up: SIMD3(0, 0.0009998977, -0.9999994))
        // Chase is still easing after the car then, from where the view from above was.
        let others =
            follows
            ? [
                inCar, trackside,
                Settled(
                    camera: .chase, position: SIMD3(-8.322374, 14.658655, 27.767767),
                    forward: SIMD3(-0.59895056, -0.52607274, -0.60374314),
                    up: SIMD3(-0.37050444, 0.8504396, -0.37346882)),
                Settled(
                    camera: .free, position: SIMD3(11.7248955, 33.936855, 61.464333), forward: freeForward, up: freeUp),
            ]
            : [
                inCar, trackside,
                Settled(
                    camera: .chase, position: SIMD3(-7.992576, 19.197803, 27.437971),
                    forward: SIMD3(-0.51019734, -0.68935835, -0.5142801),
                    up: SIMD3(-0.4855033, 0.7244207, -0.48938882)),
                Settled(
                    camera: .free, position: SIMD3(29.731222, 31.765533, 43.458008), forward: freeForward, up: freeUp),
            ]
        return (above, others)
    }

    @MainActor @Test(arguments: [true, false])
    func aSettledCameraIsWhereItWas(follows: Bool) throws {
        let (above, others) = Self.settled(follows: follows)
        let scale: Float = follows ? 110 : 58.01126937866211
        for other in others {
            for (from, wanted) in [(other, above), (above, other)] {
                let scene = TrackScene(field: try TrackSceneTests.field())
                let lap = follows ? scene.field.laps[0].id : nil
                for camera in [from.camera, wanted.camera] {
                    scene.set(camera: camera, following: lap)
                    _ = try TrackSceneCameraTests.run(scene)
                }
                let frame = try TrackSceneCameraTests.Frame(scene)
                let place = Comment(rawValue: "\(from.camera) to \(wanted.camera)")
                #expect(simd_length(frame.position - wanted.position) < 0.001, place)
                #expect(simd_length(frame.forward - wanted.forward) < 0.0001, place)
                #expect(simd_length(frame.up - wanted.up) < 0.0001, place)
                #expect(frame.isFlat == (wanted.camera == .above) && frame.fieldOfView == wanted.fieldOfView, place)
                #expect(abs(frame.scale - scale) < 0.0001, place)
                #expect(scene.scene.fogStartDistance == 800 && scene.scene.fogEndDistance == 4_000, place)
                #expect(scene.cameraNode.camera?.zFar == 6_000, place)
            }
        }
    }
}
