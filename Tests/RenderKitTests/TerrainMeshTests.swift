import CoreGraphics
import Foundation
import ProjectModel
import SceneKit
import TelemetryKit
import Testing
import simd

@testable import RenderKit

/// The ground under Replay's road from a circuit's aerial photo (#918). Every picture is invented.
@Suite("The aerial photo as Replay's ground (#918)")
struct TerrainMeshTests {
    /// A road 12 m wide and as steep as 15 %, pinched in the middle so that it bends both ways.
    static func hillyTrack(height: Double = 6) -> TrackModel {
        let plane = TrackModel.Plane(latitude0: 40, longitude0: -100)
        let count = 220
        func place(_ index: Int) -> SIMD3<Double> {
            let angle = Double(index % count) / Double(count) * 2 * .pi
            let radius = 95 + 40 * cos(2 * angle)
            return SIMD3(
                radius * sin(angle) * 1.6, radius * cos(angle),
                height * (1 + sin(angle * 2 + 0.7) * 0.6 + cos(angle) * 0.4))
        }
        let low = (0..<count).map { place($0).z }.min() ?? 0
        var length = 0.0
        let samples = (0..<count).map { index -> TrackModel.Sample in
            let along = place(index + 1) - place(index + count - 1)
            length += simd_length(place(index + 1) - place(index))
            return TrackModel.Sample(
                position: place(index) - SIMD3(0, 0, low), heading: atan2(along.x, along.y) * 180 / .pi, leftWidth: 5,
                rightWidth: 7, kerbLeft: false, kerbRight: index % 40 < 10)
        }
        return TrackModel(
            plane: plane, stepMeters: length / Double(count), lengthMeters: length, samples: samples, corners: [],
            hasElevation: true)
    }

    /// The fixture's picture over the track's surroundings, `margin` metres beyond its line on every side.
    static func photo(of track: TrackModel, margin: Double = 160) throws -> MapBackground {
        let east = track.samples.map(\.position.x)
        let north = track.samples.map(\.position.y)
        let southWest = track.plane.coordinate(
            at: SIMD2((east.min() ?? 0) - margin, (north.min() ?? 0) - margin))
        let northEast = track.plane.coordinate(
            at: SIMD2((east.max() ?? 0) + margin, (north.max() ?? 0) + margin))
        let extent = try #require(
            GeoBox(
                west: southWest.longitude, south: southWest.latitude, east: northEast.longitude,
                north: northEast.latitude))
        return MapBackground(covering: extent, image: try picture())
    }

    /// `Tests/Fixtures/.aerial/aerial.png`: red in its north-east corner, blue north-west, yellow
    /// south-east, white south-west.
    static func picture() throws -> CGImage {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/.aerial/aerial.png")
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The height of the mesh over (east, north), from the triangle that is there.
    static func height(of mesh: MeshArrays, east: Double, north: Double) -> Double? {
        let at = SIMD2(Float(east), Float(-north))
        for start in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { mesh.positions[Int(mesh.indices[start + $0])] }
            let flat = corners.map { SIMD2($0.x, $0.z) }
            func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
            let area = cross(flat[1] - flat[0], flat[2] - flat[0])
            let second = cross(at - flat[0], flat[2] - flat[0]) / area
            let third = cross(flat[1] - flat[0], at - flat[0]) / area
            guard second >= -0.000_1, third >= -0.000_1, second + third <= 1.000_1 else { continue }
            return Double(corners[0].y + (corners[1].y - corners[0].y) * second + (corners[2].y - corners[0].y) * third)
        }
        return nil
    }

    @Test func theGroundStaysJustUnderTheRoadOnAHill() throws {
        let track = Self.hillyTrack()
        let ground = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track))
        var gaps: [Double] = []
        for sample in track.samples.enumerated().filter({ $0.offset % 2 == 0 }).map(\.element) {
            let band = RoadMesh.Band(side: nil, inset: 0, outset: 0)
            let (left, right) = RoadMesh.edges(of: sample, band: band)
            for place in [left, sample.position, right] {
                let height = try #require(Self.height(of: ground.terrain.mesh, east: place.x, north: place.y))
                gaps.append(place.z - height)
            }
        }
        let least = try #require(gaps.min())
        let most = try #require(gaps.max())
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        #expect(least >= 0.13, "the ground came up to \(least) m under the road")
        #expect(mean < 0.3 && most < 0.8, "the road floats: \(mean) m on average, \(most) m at most")
    }

    @Test func everyFigureIsFiniteAndEveryTriangleFacesUp() throws {
        let track = Self.hillyTrack()
        let mesh = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track)).terrain.mesh
        #expect(mesh.positions.count == mesh.normals.count && mesh.positions.count == mesh.uvs.count)
        #expect(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        #expect(mesh.normals.allSatisfy { $0.y > 0 && abs(simd_length($0) - 1) < 0.001 })
        #expect(mesh.uvs.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        #expect(mesh.indices.allSatisfy { Int($0) < mesh.positions.count })
        for start in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { mesh.positions[Int(mesh.indices[start + $0])] }
            #expect(simd_cross(corners[1] - corners[0], corners[2] - corners[0]).y > 0)
        }
    }

    /// The picture's north-east corner is at the north-east of the scene, by SceneKit's own idea of which
    /// row of a picture v = 0 is: a plane shows a picture upright, so the plane's top has the top row.
    @Test func northIsUp() throws {
        let track = Self.hillyTrack()
        let photo = try Self.photo(of: track)
        let mesh = try #require(AerialGround.make(photo: photo, track: track)).terrain.mesh
        let northEast = try #require(mesh.uvs.firstIndex(of: SIMD2(1, 0)))
        let place = mesh.positions[northEast]
        let wanted = track.plane.point(latitude: photo.northEast.latitude, longitude: photo.northEast.longitude)
        #expect(abs(Double(place.x) - wanted.x) < 0.01 && abs(Double(-place.z) - wanted.y) < 0.01)
        #expect(place.x == mesh.positions.map(\.x).max() && place.z == mesh.positions.map(\.z).min())
        // What is halfway between is halfway across the picture, as the photo says it is.
        let middle = track.plane.coordinate(at: SIMD2(10, -20))
        let pixel = photo.point(latitude: middle.latitude, longitude: middle.longitude)
        let size = SIMD2(mesh.positions.map(\.x).max() ?? 0, mesh.positions.map(\.z).max() ?? 0)
        let corner = SIMD2(mesh.positions.map(\.x).min() ?? 0, mesh.positions.map(\.z).min() ?? 0)
        let u = (10 - Double(corner.x)) / Double(size.x - corner.x)
        let v = (20 - Double(corner.y)) / Double(size.y - corner.y)
        #expect(abs(u * 480 - pixel.x) < 0.1 && abs(v * 480 - pixel.y) < 0.1)

        let plane = SCNPlane(width: 2, height: 2)
        let corners = try #require(plane.sources(for: .vertex).first).vectors
        let textures = try #require(plane.sources(for: .texcoord).first).vectors
        let top = try #require(corners.indices.first { corners[$0].x > 0 && corners[$0].y > 0 })
        #expect(textures[top].x == 1 && textures[top].y == 0, "SceneKit draws a picture's first row at v = 0")
    }

    @Test func theBorderComesDownToTheFlatGroundAndFadesIntoIt() throws {
        let track = Self.hillyTrack()
        let ground = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track))
        let mesh = ground.terrain.mesh
        let level = Float((track.samples.map(\.position.z).min() ?? 0) - AerialGround.flatGroundDrop)
        let border = mesh.uvs.indices.filter { [0, 1].contains(mesh.uvs[$0].x) || [0, 1].contains(mesh.uvs[$0].y) }
        #expect(!border.isEmpty && border.allSatisfy { abs(mesh.positions[$0].y - level) < 0.001 })
        // No step on the way: nothing steeper than the hill it comes down from over the band it has.
        let steepest = mesh.normals.map { acos(min($0.y, 1)) * 180 / .pi }.max() ?? 0
        #expect(steepest < 40, "a bank of \(steepest)°")
        #expect(ground.terrain.bandMeters > 100 && ground.terrain.bandMeters <= 200)

        let color = ReplayStyle().ground
        let pixels = try Self.pixels(of: ground.picture)
        for (x, y) in [(0, 0), (479, 0), (0, 479), (479, 479), (240, 0), (0, 240)] {
            let pixel = pixels(x, y)
            #expect(
                abs(Double(pixel.x) - color.red * 255) <= 3 && abs(Double(pixel.y) - color.green * 255) <= 3
                    && abs(Double(pixel.z) - color.blue * 255) <= 3, "\(pixel) at \(x), \(y)")
        }
        // And the middle is the photo itself.
        let original = try Self.pixels(of: try Self.picture())
        #expect(pixels(250, 250) == original(250, 250))
    }

    @Test func aPhotoThatDoesNotReachRoundTheRoadIsNotUsed() throws {
        let track = Self.hillyTrack()
        #expect(AerialGround.make(photo: try Self.photo(of: track, margin: 30), track: track) == nil)
        #expect(AerialGround.make(photo: try Self.photo(of: track, margin: -50), track: track) == nil)
        #expect(AerialGround.make(photo: try Self.photo(of: track, margin: 80), track: track) != nil)
    }

    @Test func aLargePlaceHasLargerCells() throws {
        let track = Self.hillyTrack()
        let far = SIMD2(4_000.0, 1_500.0)
        let terrain = try #require(TerrainMesh.make(track: track, southWest: -far, northEast: far, level: 0))
        #expect(terrain.mesh.vertexCount == 257 * 257)
    }

    @MainActor @Test func theSceneShowsThePhotoAndGoesBackToThePlainGround() throws {
        let track = Self.hillyTrack()
        let field = ReplayField(track: track, laps: [])
        func node(_ name: String, in scene: TrackScene) -> SCNNode? {
            scene.scene.rootNode.childNode(withName: name, recursively: false)
        }
        // Without a photo, what it was before there were any.
        let plain = TrackScene(field: field)
        #expect(node("terrain", in: plain) == nil)
        let flat = try #require(node("ground", in: plain))
        #expect(flat.renderingOrder == 0 && flat.geometry?.firstMaterial?.writesToDepthBuffer == true)

        // One that arrives while the window is open.
        let ground = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track))
        plain.ground = ground
        #expect(node("terrain", in: plain)?.isHidden == false && flat.renderingOrder < 0)
        plain.showsPhoto = false
        #expect(node("terrain", in: plain)?.isHidden == true)
        #expect(flat.renderingOrder == 0 && flat.geometry?.firstMaterial?.writesToDepthBuffer == true)
        plain.ground = nil
        #expect(node("terrain", in: plain) == nil)

        let scene = TrackScene(field: field, ground: ground)
        #expect(node("terrain", in: scene)?.isHidden == false && node("road", in: scene) != nil)
    }

    /// Reads (red, green, blue) at a pixel, top row first.
    static func pixels(of image: CGImage) throws -> (Int, Int) -> SIMD3<UInt8> {
        let width = image.width
        var bytes = [UInt8](repeating: 0, count: width * image.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(
                CGContext(
                    data: buffer.baseAddress, width: width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: image.height))
        }
        let read = bytes
        return { x, y in
            let start = (y * width + x) * 4
            return SIMD3(read[start], read[start + 1], read[start + 2])
        }
    }
}

extension SCNGeometrySource {
    /// The source's vectors, two or three figures each, the third 0 where there is none.
    fileprivate var vectors: [SIMD3<Float>] {
        (0..<vectorCount).map { index in
            var vector = SIMD3<Float>()
            for component in 0..<min(componentsPerVector, 3) {
                let offset = dataOffset + index * dataStride + component * bytesPerComponent
                vector[component] = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Float.self) }
            }
            return vector
        }
    }
}
