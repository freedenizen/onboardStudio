import Foundation
import TelemetryKit
import Testing
import simd

@testable import RenderKit

@Suite("Replay meshes (#414)")
struct ReplayMeshTests {
    /// A square-ish loop of 40 samples, 4 m apart, flat, its road 2 m to the left of the line and
    /// 4 m to the right; kerbs on samples 10–14 left.
    static func track(elevated: Bool = false) -> TrackModel {
        let count = 40
        let step = 4.0
        let samples = (0..<count).map { index -> TrackModel.Sample in
            let angle = Double(index) / Double(count) * 2 * .pi
            let radius = Double(count) * step / (2 * .pi)
            // Clockwise round the loop, starting due east of the centre heading south.
            let position = SIMD3(radius * cos(angle), -radius * sin(angle), elevated ? 3 * sin(angle) + 3 : 0)
            let heading = (180 + angle * 180 / .pi).truncatingRemainder(dividingBy: 360)
            return TrackModel.Sample(
                position: position, heading: heading, leftWidth: 2, rightWidth: 4,
                kerbLeft: (10...14).contains(index), kerbRight: (20...22).contains(index))
        }
        return TrackModel(
            plane: .init(latitude0: 0, longitude0: 0), stepMeters: step, lengthMeters: Double(count) * step,
            samples: samples, corners: [], hasElevation: elevated)
    }

    @Test func theRoadIsAClosedStripTwoVerticesWide() {
        let track = Self.track()
        let mesh = RoadMesh.make(track: track)
        #expect(mesh.vertexCount == (track.samples.count + 1) * 2, "a pair per sample, and the seam pair")
        #expect(mesh.triangleCount == track.samples.count * 2)
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.vertexCount })
        #expect(mesh.normals.allSatisfy { abs($0.y - 1) < 1e-5 }, "flat: every normal straight up")
        // The first pair straddles the first sample, 6 m apart, at road level: 2 m to its left and
        // 4 m to its right, which heading south is east (+x) and west.
        let left = mesh.positions[0]
        let right = mesh.positions[1]
        #expect(abs(simd_length(left - right) - 6) < 1e-4)
        #expect(left.y == 0 && right.y == 0)
        let line = SceneCoordinates.vector(track.samples[0].position)
        #expect(simd_length(left - (line + SIMD3(2, 0, 0))) < 1e-4)
        #expect(simd_length(right - (line - SIMD3(4, 0, 0))) < 1e-4)
        // Heading south at the first sample: right is west (−x).
        #expect(right.x < left.x)
        // Counter-clockwise from above: every triangle's normal (y of the cross product) is up.
        #expect(Self.facesUp(mesh), "front face up")
        // The seam pair sits on the first pair.
        let seamLeft = mesh.positions[mesh.vertexCount - 2]
        #expect(simd_length(seamLeft - left) < 1e-4)
        // UVs run along the strip in metres ÷ 10.
        #expect(mesh.uvs[2].y == Float(track.stepMeters) / 10 && mesh.uvs[0].x == 0 && mesh.uvs[1].x == 1)
    }

    @Test func slopesTiltTheNormalsAndTheSceneIsYUp() {
        let mesh = RoadMesh.make(track: Self.track(elevated: true))
        #expect(mesh.positions.contains { $0.y > 5 }, "up is y")
        #expect(mesh.normals.allSatisfy { $0.y > 0.9 }, "a gentle hill still faces up")
        #expect(mesh.normals.contains { abs($0.x) > 1e-3 || abs($0.z) > 1e-3 }, "and leans with the slope")
        // The coordinate mapping: east → x, up → y, north → −z.
        #expect(SceneCoordinates.vector(SIMD3(1, 2, 3)) == SIMD3<Float>(1, 3, -2))
        // A heading of 90° (east): the node yaws −90° and faces +x.
        let east = SceneCoordinates.forward(ofHeading: 90)
        #expect(abs(east.x - 1) < 1e-6 && abs(east.z) < 1e-6)
        #expect(abs(SceneCoordinates.yaw(fromHeading: 90) + .pi / 2) < 1e-6)
        let north = SceneCoordinates.forward(ofHeading: 0)
        #expect(abs(north.z + 1) < 1e-6)
    }

    @Test func kerbsOnlyWhereFlaggedAndOutsideTheEdge() {
        let track = Self.track()
        let mesh = KerbMesh.make(track: track)
        // Left kerb on 5 samples (a run of 5 pairs, 4 quads) and a right kerb on three (2 quads).
        #expect(mesh.vertexCount == 16)
        #expect(mesh.triangleCount == 12)
        #expect(Self.facesUp(mesh), "front face up")
        let road = RoadMesh.make(track: track)
        // Every kerb vertex is on the road's edge or a kerb's width beyond it, and a touch above it:
        // clockwise round the loop, the left edge is 2 m outside the line and the right 4 m inside.
        let radius = Double(track.samples.count) * track.stepMeters / (2 * .pi)
        for (index, position) in mesh.positions.enumerated() {
            let fromLine = sqrt(Double(position.x * position.x + position.z * position.z)) - radius
            let wanted = index < 10 ? [3.0, 2.0] : [-4.0, -5.0]
            #expect(abs(fromLine - wanted[index % 2]) < 0.01, "vertex \(index) is \(fromLine) m outside the line")
            #expect(abs(Double(position.y) - KerbMesh.lift) < 1e-5)
        }
        #expect(road.positions.allSatisfy { $0.y == 0 })
        #expect(KerbMesh.make(track: Self.trackWithoutKerbs()).vertexCount == 0)
    }

    /// A road at a circuit's real edges (#918) is a sound strip, round a hairpin too: a line of 11 m
    /// radius with its edge 8 m inside it.
    @Test func aRoadAtRealEdgesDoesNotFoldRoundAHairpin() throws {
        let (straight, radius) = (120.0, 11.0)
        let lap = 2 * straight + 2 * .pi * radius
        /// Clockwise round two straights and two hairpins, `out` metres outside the line.
        func point(_ along: Double, out: Double) -> SIMD2<Double> {
            let half = along.truncatingRemainder(dividingBy: lap / 2)
            let far = along.truncatingRemainder(dividingBy: lap) >= lap / 2
            let angle = max(0, half - straight) / radius
            let place = SIMD2(
                min(half, straight) + (radius + out) * sin(angle), (radius + out) * cos(angle))
            return far ? SIMD2(straight - place.x, -place.y) : place
        }
        let plane = TrackModel.Plane(latitude0: 47, longitude0: 11)
        func places(out: Double, step: Double) -> [GeoPoint] {
            stride(from: 0, to: lap, by: step).map {
                let place = plane.coordinate(at: point($0, out: out))
                return GeoPoint(latitude: place.latitude, longitude: place.longitude)
            }
        }
        let line = places(out: 0, step: 1)
        let times = line.indices.map { Double($0) / 20 }
        func channel(_ role: ChannelRole, _ unit: TelemetryUnit, _ values: [Double]) -> Channel {
            Channel(role: role, name: "\(role)", unit: unit, times: times, values: values)
        }
        let session = TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                channel(.latitude, .degrees, line.map(\.latitude)),
                channel(.longitude, .degrees, line.map(\.longitude)),
                channel(.distance, .meters, line.indices.map(Double.init)),
            ], laps: [Lap(number: 1, start: 0, end: times[times.count - 1], isComplete: true)])
        let reference = try #require(LapProfile(lap: session.laps[0], in: session))
        let edges = TrackEdges(
            left: places(out: 5, step: 3), right: places(out: -8, step: 3), source: .init(kind: .drawn))
        let track = try #require(TrackModel.make(reference: reference, edges: edges))
        #expect(abs(track.samples[10].leftWidth - 5) < 0.1 && abs(track.samples[10].rightWidth - 8) < 0.1)
        let mesh = RoadMesh.make(track: track)
        #expect(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(mesh.normals.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(Self.facesUp(mesh), "a folded quad faces down")
    }

    /// Whether every triangle is wound counter-clockwise seen from above.
    static func facesUp(_ mesh: MeshArrays) -> Bool {
        stride(from: 0, to: mesh.indices.count, by: 3).allSatisfy { first in
            let corners = (first..<first + 3).map { mesh.positions[Int(mesh.indices[$0])] }
            return simd_cross(corners[1] - corners[0], corners[2] - corners[0]).y > 0
        }
    }

    static func trackWithoutKerbs() -> TrackModel {
        let base = track()
        return TrackModel(
            plane: base.plane, stepMeters: base.stepMeters, lengthMeters: base.lengthMeters,
            samples: base.samples.map { sample in
                var plain = sample
                plain.kerbLeft = false
                plain.kerbRight = false
                return plain
            }, corners: [], hasElevation: false)
    }

    @Test func aLapLineIsAThinRibbonLiftedOffTheRoad() {
        let points: [SIMD3<Double>] = (0..<10).map { SIMD3(Double($0) * 2, 0, 0.05) }  // due east
        let mesh = LapRibbon.make(points: points, width: 0.3, lift: 0.05)
        #expect(mesh.vertexCount == 20 && mesh.triangleCount == 18)
        let left = mesh.positions[0]
        let right = mesh.positions[1]
        #expect(abs(simd_length(left - right) - 0.3) < 1e-5)
        #expect(abs(left.y - 0.1) < 1e-5, "its own 5 cm plus the lift")
        // Heading east, right is south (+z in the scene).
        #expect(right.z > left.z)
        #expect(LapRibbon.make(points: [SIMD3(0, 0, 0)]).vertexCount == 0)
    }
}
