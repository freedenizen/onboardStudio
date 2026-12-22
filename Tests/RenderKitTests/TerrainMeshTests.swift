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

    /// Across the road from the outside of one kerb to that of the other, at the samples and at places
    /// between them, on the road as it is drawn: straight from each sample's edge to the next one's.
    @Test func theGroundStaysJustUnderTheRoadOnAHill() throws {
        let track = Self.hillyTrack()
        let ground = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track))
        func row(_ sample: TrackModel.Sample) -> [SIMD3<Double>] {
            let road = RoadMesh.edges(of: sample, band: RoadMesh.Band(side: nil, inset: 0, outset: 0))
            let left = RoadMesh.edges(of: sample, band: RoadMesh.Band(side: .left, inset: 0, outset: KerbMesh.width))
            let right = RoadMesh.edges(of: sample, band: RoadMesh.Band(side: .right, inset: 0, outset: KerbMesh.width))
            return [left.left, road.left, sample.position, road.right, right.right]
        }
        var gaps: [Double] = []
        for index in track.samples.indices {
            let here = row(track.samples[index])
            let next = row(track.samples[(index + 1) % track.samples.count])
            for part in [0, 0.3, 0.5, 0.8] {
                for (from, to) in zip(here, next) {
                    let place = from + (to - from) * part
                    let height = try #require(ground.terrain.height(at: SIMD2(place.x, place.y)))
                    gaps.append(place.z - height)
                }
            }
        }
        let least = try #require(gaps.min())
        let most = try #require(gaps.max())
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        #expect(least >= 0.13, "the ground came up to \(least) m under the road")
        #expect(mean < 0.3 && most < 0.8, "the road floats: \(mean) m on average, \(most) m at most")
    }

    /// `height(at:)` is what stands things on the ground, so it has to be the ground that is drawn.
    @Test func theHeightAskedForIsTheHeightDrawn() throws {
        let track = Self.hillyTrack()
        let terrain = try #require(AerialGround.make(photo: try Self.photo(of: track), track: track)).terrain
        for place in [SIMD2(0.0, 0.0), SIMD2(61.3, -40.2), SIMD2(-120.7, 88.8), SIMD2(150.1, 100.9)] {
            let drawn = try #require(Self.height(of: terrain.mesh, east: place.x, north: place.y))
            let told = try #require(terrain.height(at: place))
            #expect(abs(told - drawn) < 0.001, "\(told) for \(drawn) at \(place)")
        }
        #expect(terrain.height(at: SIMD2(5_000, 0)) == nil && terrain.height(at: SIMD2(0, -5_000)) == nil)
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
        /// Where the vertex with the picture's (u, v) is, in the track's plane.
        func place(_ u: Float, _ v: Float) throws -> SIMD2<Double> {
            let vertex = mesh.positions[try #require(mesh.uvs.firstIndex(of: SIMD2(u, v)))]
            return SIMD2(Double(vertex.x), Double(-vertex.z))
        }
        let southWest = track.plane.point(latitude: photo.southWest.latitude, longitude: photo.southWest.longitude)
        let northEast = track.plane.point(latitude: photo.northEast.latitude, longitude: photo.northEast.longitude)
        #expect(simd_distance(try place(0, 0), SIMD2(southWest.x, northEast.y)) < 0.01, "first row, first column")
        #expect(simd_distance(try place(1, 0), northEast) < 0.01)
        #expect(simd_distance(try place(0, 1), southWest) < 0.01)
        #expect(simd_distance(try place(1, 1), SIMD2(northEast.x, southWest.y)) < 0.01)
        // Every vertex inside shows the pixel that the photo says is at that place.
        let width = Double(photo.image.width)
        let height = Double(photo.image.height)
        for index in stride(from: 0, to: mesh.positions.count, by: 7) {
            let vertex = mesh.positions[index]
            let coordinate = track.plane.coordinate(at: SIMD2(Double(vertex.x), Double(-vertex.z)))
            let pixel = photo.point(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let shown = SIMD2(Double(mesh.uvs[index].x) * width, Double(mesh.uvs[index].y) * height)
            #expect(simd_distance(shown, SIMD2(pixel.x, pixel.y)) < 0.1, "\(shown) for \(pixel)")
        }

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

    /// Fading draws the picture again, which is where it could be turned over: four quarters of four
    /// colours are each still where they were, right up to the band.
    @Test func fadingNeitherFlipsNorMirrorsThePicture() throws {
        let side = 200
        let quarters: [SIMD3<UInt8>] = [  // North-west, north-east, south-west, south-east.
            SIMD3(200, 0, 0), SIMD3(0, 200, 0), SIMD3(0, 0, 200), SIMD3(200, 200, 0),
        ]
        var bytes: [UInt8] = []
        for y in 0..<side {
            for x in 0..<side {
                let color = quarters[(y < side / 2 ? 0 : 2) + (x < side / 2 ? 0 : 1)]
                bytes += [color.x, color.y, color.z, 255]
            }
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try #require(
            CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        // The band is 20 pixels at the sides and 40 at the top and bottom, so it cannot be turned either.
        let faded = try #require(
            AerialGround.faded(image, into: RGBAColor(red: 1, green: 1, blue: 1), band: SIMD2(0.1, 0.2)))
        #expect(faded.width == side && faded.height == side)
        let pixels = try Self.pixels(of: faded)
        for (quarter, x, y) in [(0, 23, 43), (1, 176, 43), (2, 23, 156), (3, 176, 156)] {
            let (found, wanted) = (pixels(x, y), quarters[quarter])
            let off = (0..<3).map { abs(Int(found[$0]) - Int(wanted[$0])) }.max() ?? 255
            #expect(off <= 3, "\(found) for \(wanted) at \(x), \(y)")
        }
        let (side1, top) = (pixels(10, 60), pixels(60, 10))
        #expect(side1.y > 100 && side1.y < 155, "half faded 10 in from the side: \(side1)")
        #expect(top.y > 180, "nearly all faded 10 down from the top: \(top)")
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

/// What stands beside the road against a neighbouring leg's hill (#918).
@Suite("Posts, signs and cameras on the aerial photo's ground (#918)")
struct TerrainStandingTests {
    /// A stadium 700 m long whose two straights are 30 m apart and 10 m different in height. The lower one
    /// is driven with the higher on its left.
    static func twoLegs(corners: [Corner] = []) -> TrackModel {
        let (half, radius, step) = (300.0, 15.0, 4.0)
        let bend = Double.pi * radius
        let length = 4 * half + 2 * bend
        let count = Int(length / step)
        let samples = (0..<count).map { index -> TrackModel.Sample in
            let along = Double(index) / Double(count) * length
            let place: SIMD2<Double>
            let heading: Double
            let height: Double
            switch along {
            case ..<(2 * half):  // West along the low straight.
                (place, heading, height) = (SIMD2(half - along, 15), 270, 0)
            case ..<(2 * half + bend):
                let part = (along - 2 * half) / bend
                let angle = part * .pi
                (place, heading) = (SIMD2(-half - radius * sin(angle), radius * cos(angle)), 270 - part * 180)
                height = 10 * part * part * (3 - 2 * part)
            case ..<(4 * half + bend):  // East along the high one.
                (place, heading, height) = (SIMD2(-half + along - 2 * half - bend, -15), 90, 10)
            default:
                let part = (along - 4 * half - bend) / bend
                let angle = part * .pi
                (place, heading) = (SIMD2(half + radius * sin(angle), -radius * cos(angle)), 90 - part * 180)
                height = 10 - 10 * part * part * (3 - 2 * part)
            }
            return TrackModel.Sample(
                position: SIMD3(place.x, place.y, height), heading: heading, leftWidth: 5, rightWidth: 5,
                kerbLeft: false, kerbRight: false)
        }
        return TrackModel(
            plane: .init(latitude0: 40, longitude0: -100), stepMeters: length / Double(count), lengthMeters: length,
            samples: samples, corners: corners, hasElevation: true)
    }

    /// Half way along the low straight, and half way along the high one.
    static let corners = [300.0, 947.0].map {
        Corner(
            startDistance: $0 - 20, endDistance: $0 + 20, apexDistance: $0, headingChangeDegrees: 40,
            lapLengthMeters: 1_294)
    }

    /// What the ground is `scene` stands on at a place in it.
    static func drawn(_ ground: AerialGround, under place: SIMD3<Float>) throws -> Float {
        Float(
            try #require(
                TerrainMeshTests.height(of: ground.terrain.mesh, east: Double(place.x), north: Double(-place.z))))
    }

    static func ground(for track: TrackModel) throws -> AerialGround {
        try #require(AerialGround.make(photo: try TerrainMeshTests.photo(of: track), track: track))
    }

    @MainActor @Test func theTracksideCameraIsNeverInAHill() throws {
        let track = Self.twoLegs()
        let ground = try Self.ground(for: track)
        let plain = TrackScene.tracksidePosts(track)
        // Without standing on the ground some would be metres inside the bank between the legs.
        let sunk = try plain.filter { try Self.drawn(ground, under: $0) > $0.y + 1 }
        #expect(!sunk.isEmpty, "the fixture has no hill to be in")

        let scene = TrackScene(field: ReplayField(track: track, laps: []), ground: ground)
        #expect(scene.posts.count == plain.count)
        for (post, before) in zip(scene.posts, plain) {
            #expect(post.y >= (try Self.drawn(ground, under: post)) + TrackScene.postHeight - 0.01)
            #expect(post.x == before.x && post.z == before.z && post.y >= before.y, "never lower than on the plain")
        }
        // The photo put away, everything is where it was without one; and back.
        let stood = scene.posts
        scene.showsPhoto = false
        #expect(scene.posts == plain)
        scene.showsPhoto = true
        #expect(scene.posts == stood)
        scene.ground = nil
        #expect(scene.posts == plain)
    }

    @MainActor @Test func aCornersSignStandsOnTheGround() throws {
        let track = Self.twoLegs(corners: Self.corners)
        let ground = try Self.ground(for: track)
        let scene = TrackScene(field: ReplayField(track: track, laps: []), ground: ground)
        #expect(scene.signs.count == 2)
        func ends(of sign: TrackScene.Sign) throws -> (foot: Float, top: Float) {
            let length = Float(try #require(sign.post.geometry as? SCNCylinder).height)
            let middle = Float(sign.post.position.y)
            return (middle - length / 2, middle + length / 2)
        }
        for sign in scene.signs {
            let height = try Self.drawn(ground, under: sign.foot)
            let post = try ends(of: sign)
            #expect(abs(post.foot - height) < 0.01, "its post ends \(post.foot - height) m off the ground")
            #expect(abs(post.top - Float(sign.label.position.y)) < 0.01)
            #expect(post.top >= height + 2.49 && post.top >= sign.foot.y + 2.49)
        }
        scene.showsPhoto = false
        for sign in scene.signs {
            let post = try ends(of: sign)
            #expect(abs(post.foot - sign.foot.y) < 0.001 && abs(post.top - sign.foot.y - 2.5) < 0.001)
        }
    }

    /// The free camera orbiting low about the lower leg would look out from inside the bank.
    @MainActor @Test func noCameraLooksFromInsideTheGround() throws {
        let track = Self.twoLegs()
        let ground = try Self.ground(for: track)
        let scene = TrackScene(field: ReplayField(track: track, laps: []), ground: ground)
        var raised = 0
        for camera in [ReplayCamera.free, .trackside] {
            scene.set(camera: camera, following: nil)
            for yaw in stride(from: Float(0), to: 6.28, by: 0.4) {
                scene.orbit = .init()
                (scene.orbit.yaw, scene.orbit.pitch, scene.orbit.distance) = (yaw, 0, 20)
                scene.showsPhoto = false
                for _ in 0..<3 { scene.apply(time: 0, dt: 0.5) }
                let without = Float(scene.cameraNode.position.y)
                scene.showsPhoto = true
                scene.apply(time: 0, dt: 0.5)
                let position = SIMD3<Float>(scene.cameraNode.position)
                #expect(position.y >= (try Self.drawn(ground, under: position)) + 0.99)
                if camera == .free, position.y > without + 0.1 { raised += 1 }
            }
        }
        #expect(raised > 0, "the fixture has no place where the camera had to be raised")
    }

    /// A lap ticked makes a new scene; the photo in it is not handed to the graphics card again.
    @MainActor @Test func theNextSceneTakesTheGroundOverAsDrawn() throws {
        let track = Self.twoLegs()
        let ground = try Self.ground(for: track)
        let field = ReplayField(track: track, laps: [])
        let first = TrackScene(field: field, ground: ground)
        let drawn = try #require(first.terrain?.geometry)
        let second = TrackScene(field: field, ground: ground, previous: first)
        #expect(second.terrain?.geometry === drawn)
        #expect(first.terrain?.parent != nil, "the scene before is still whole while it is on screen")
        let other = TrackScene(field: field, ground: try Self.ground(for: track), previous: second)
        #expect(other.terrain != nil && other.terrain?.geometry !== drawn)
        #expect(TrackScene(field: field, previous: second).terrain == nil)
    }
}
