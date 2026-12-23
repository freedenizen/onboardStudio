import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// A circuit's edges measured from its aerial photo (#918), on pictures painted here of roads whose edges
/// are known.
@Suite("Edges measured from an aerial photo (#918)")
struct EdgeMeasurementTests {
    /// A pixel and a half.
    static let near = PaintedCircuit.pixel * 1.5

    static func measured(
        _ circuit: PaintedCircuit, session: TelemetrySession? = nil, options: EdgeMeasurement.Options = .init()
    ) throws -> EdgeOffsets {
        let (pixels, extent) = try circuit.picture()
        let laps = PaintedCircuit.profiles(of: session ?? circuit.session())
        return try EdgeMeasurement.offsets(
            on: pixels, covering: extent, along: .init(reference: try #require(laps.first), all: laps),
            options: options
        ).get()
    }

    /// One place of a measured edge beside what is really there.
    struct Found {
        let side: TrackEdges.Side
        let along: Double
        /// Metres further from the middle of the road than the real edge.
        let off: Double
        let halfWidth: Double
        let standing: EdgeOffsets.Standing
    }

    static func compare(_ edges: EdgeOffsets, with circuit: PaintedCircuit) -> [Found] {
        [TrackEdges.Side.left, .right].flatMap { side in
            edges[side].indices.map { index -> Found in
                let place = edges.line.place(side, edges[side][index].offset, at: index)
                let point =
                    PaintedCircuit.plane.point(latitude: place.latitude, longitude: place.longitude) - circuit.gpsError
                // What the laps say is there is the photo's place moved by the GPS's error, and back again.
                let (along, right) = PaintedCircuit.whereabouts(of: point + circuit.gpsError)
                let out = side == .right ? right : -right
                return Found(
                    side: side, along: along, off: out - circuit.halfWidth(along), halfWidth: circuit.halfWidth(along),
                    standing: edges[side][index].standing)
            }
        }
    }

    static func found(_ circuit: PaintedCircuit, session: TelemetrySession? = nil) throws -> [Found] {
        compare(try measured(circuit, session: session), with: circuit)
    }

    /// The furthest any of `found` is from the real edge.
    static func worst(_ found: [Found]) -> Double { found.map { abs($0.off) }.max() ?? .infinity }

    /// Whether every place in doubt is on `side` within `reach` metres of the stretch from `first` to `last`,
    /// and all of that stretch is.
    static func isInDoubt(
        _ found: [Found], _ side: TrackEdges.Side, from first: Double, to last: Double, reach: Double = 12
    ) -> Bool {
        found.allSatisfy { place in
            let isIn = place.side == side && place.along > first && place.along < last
            let isNear = place.side == side && place.along > first - reach && place.along < last + reach
            return place.standing == .known ? !isIn : isNear
        }
    }

    // MARK: - Where the photo is clear

    @Test(arguments: [PaintedCircuit.tan, PaintedCircuit.green])
    func bothEdgesAreWithinAPixelAndAHalf(ground: SIMD3<Double>) throws {
        let found = try Self.found(PaintedCircuit(ground: ground))
        #expect(found.count == 360 && found.allSatisfy { $0.standing == .known })
        #expect(Self.worst(found) < Self.near, "off by \(Self.worst(found)) m")
        // The road is 10 m wide in places and 14 m in others, and is found so.
        #expect((found.map(\.halfWidth).max() ?? 0) - (found.map(\.halfWidth).min() ?? 0) > 1.9)
    }

    @Test func oneLapIsEnoughToGoBy() throws {
        let circuit = PaintedCircuit()
        let found = try Self.found(circuit, session: circuit.session(laps: 1))
        #expect(found.allSatisfy { $0.standing == .known } && Self.worst(found) < Self.near)
    }

    /// The laps are 2 m from where the photo has the road: the edges are the photo's all the same.
    @Test func lapsLoggedBesideTheRoadFindItsEdges() throws {
        let circuit = PaintedCircuit(gpsError: SIMD2(1.4, 1.4))
        let found = try Self.found(circuit)
        #expect(found.allSatisfy { $0.standing == .known } && Self.worst(found) < Self.near, "\(Self.worst(found))")
    }

    /// Start and finish apart: the first and the last place have nothing to do with each other.
    @Test func anOpenCourseIsMeasuredFromEndToEnd() throws {
        let circuit = PaintedCircuit()
        let session = circuit.session(from: 20, driving: 450)
        let edges = try Self.measured(circuit, session: session)
        #expect(!edges.line.isClosed)
        let found = Self.compare(edges, with: circuit)
        #expect(found.allSatisfy { $0.standing == .known } && Self.worst(found) < Self.near)
    }

    // MARK: - What lies on the road

    @Test func aResurfacedPatchRightAcrossIsTarmac() throws {
        let circuit = PaintedCircuit(paint: { along, _, colour in
            along > 60 && along < 110 && colour == PaintedCircuit.tarmac ? colour * 0.6 : colour
        })
        let found = try Self.found(circuit)
        #expect(found.allSatisfy { $0.standing == .known } && Self.worst(found) < Self.near)
    }

    @Test func kerbsAreNotTheRoad() throws {
        let width = PaintedCircuit().halfWidth
        let circuit = PaintedCircuit(paint: { along, right, colour in
            let out = abs(right) - width(along)
            guard out > 0, out < 1, along > 220, along < 361 else { return colour }
            return Int(along / 2) % 2 == 0 ? SIMD3(190, 40, 36) : SIMD3(235, 235, 235)
        })
        let found = try Self.found(circuit)
        #expect(found.allSatisfy { $0.standing == .known } && Self.worst(found) < Self.near)
    }

    /// The photo has a sharp edge where the shadow begins, 4 m inside the road's. It steps in and out again.
    @Test(arguments: [(80.0, 100.0), (280.0, 300.0)])
    func aShadowOverOneEdgeIsBridged(from first: Double, to last: Double) throws {
        let circuit = PaintedCircuit(paint: { $0 > first && $0 < last && $1 < -2 ? $2 * 0.35 : $2 })
        let found = try Self.found(circuit)
        #expect(Self.isInDoubt(found, .left, from: first + 4, to: last - 4))
        #expect(Self.worst(found) < Self.near, "off by \(Self.worst(found)) m")
    }

    // MARK: - What lies beside it

    /// Other tarmac along the right side for 80 m, reaching as far as the photo is looked at, 10 m out, and
    /// 4 m out, where the road is not unusually wide with it.
    @Test(arguments: [40.0, 17, 11])
    func anApronIsNotTheRoad(reaching out: Double) throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 70 && along < 150 && right > 0 && right < out ? PaintedCircuit.tarmac : colour
        })
        let found = try Self.found(circuit)
        #expect(Self.isInDoubt(found, .right, from: 70, to: 150))
        #expect(Self.worst(found) < Self.near, "off by \(Self.worst(found)) m")
    }

    /// Longer than the road beside it is compared with, so only the circuit's usual width says it is too
    /// wide. A road as wide all along, for nothing tells how wide it is beside so long an apron.
    @Test func aLongApronIsNotTheRoadEither() throws {
        let circuit = PaintedCircuit(
            halfWidth: { _ in 6 },
            paint: { along, right, colour in
                along > 20 && along < 210 && right > 0 && right < 17 ? PaintedCircuit.tarmac : colour
            })
        let found = try Self.found(circuit)
        #expect(Self.isInDoubt(found, .right, from: 20, to: 210))
        #expect(Self.worst(found) < Self.near, "off by \(Self.worst(found)) m")
    }

    /// Its mouth is short enough for the edge to go straight across it, which is where it belongs.
    @Test func aRoadLeavingTheTrackIsNotFollowed() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 100 && along < 110 && right < 0 ? PaintedCircuit.tarmac : colour
        })
        let found = try Self.found(circuit)
        #expect(Self.worst(found) < Self.near, "off by \(Self.worst(found)) m")
        #expect(found.allSatisfy { $0.standing == .known || $0.side == .left && abs($0.along - 105) < 20 })
    }

    /// Too long to say anything of from its ends: a gap, where Replay makes its own estimate.
    @Test func aStretchInDoubtForLongIsLeftOut() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 180 && along < 520 && right > 0 ? PaintedCircuit.tarmac : colour
        })
        let edges = try Self.measured(circuit)
        #expect(edges.right.filter { $0.standing == .estimated }.count > 300 / 4)
        #expect(edges.left.allSatisfy { $0.standing == .known })
        let kept = try #require(edges.edges(source: .init(kind: .aerialPhoto)))
        #expect(kept.left.count == edges.line.count && kept.right.count < edges.line.count - 75)
        #expect(kept.uncertain.isEmpty)
        // Nor is the road ever wider than the cap where it is only held in.
        let widths = zip(edges.left, edges.right).filter { $1.standing != .estimated }.map { $0.offset + $1.offset }
        #expect((widths.max() ?? 0) < 14.9)
    }

    /// Held in, but never inside where laps together drove.
    @Test func aStretchHeldInHasTheLapsOnIt() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 70 && along < 150 && right > 0 ? PaintedCircuit.tarmac : colour
        })
        let edges = try Self.measured(circuit)
        for (index, place) in edges.right.enumerated() where place.standing == .uncertain {
            let driven = try #require(edges.line.driven[index])
            #expect(place.offset >= driven.right - 0.001)
        }
    }

    // MARK: - What is refused

    static func refusal(
        _ circuit: PaintedCircuit, laps: [LapProfile]? = nil, picture: (PicturePixels, GeoBox)? = nil
    ) throws -> EdgeMeasurement.Refusal? {
        let laps = laps ?? PaintedCircuit.profiles(of: circuit.session())
        let (pixels, extent) = try picture ?? circuit.picture()
        let result = EdgeMeasurement.measure(
            pixels, covering: extent, credit: "Test", along: .init(reference: try #require(laps.first), all: laps))
        guard case .failure(let refusal) = result else { return nil }
        return refusal
    }

    @Test func aPhotoThatDoesNotShowTheEdgesIsRefused() throws {
        // All of one surface, and ground of nearly the tarmac's own colour.
        #expect(try Self.refusal(PaintedCircuit(ground: PaintedCircuit.tarmac)) == .unclear)
        #expect(try Self.refusal(PaintedCircuit(ground: SIMD3(121, 119, 114))) == .unclear)
    }

    @Test func aPhotoThatDoesNotCoverTheLapIsRefused() throws {
        let circuit = PaintedCircuit()
        let (pixels, extent) = try circuit.picture()
        let shifted = try #require(
            GeoBox(west: extent.west + 0.001, south: extent.south, east: extent.east + 0.001, north: extent.north))
        #expect(try Self.refusal(circuit, picture: (pixels, shifted)) == .notCovered)
        // A picture with nothing in it covers nothing.
        let empty = PicturePixels(width: 20, height: 20, bytes: [UInt8](repeating: 0, count: 1_600))
        #expect(try Self.refusal(circuit, picture: (empty, extent)) == .notCovered)
    }

    @Test func aSinglePixelIsNoPhoto() throws {
        let circuit = PaintedCircuit()
        let (_, extent) = try circuit.picture()
        let dot = PicturePixels(width: 1, height: 1, bytes: [90, 90, 90, 255])
        #expect(try Self.refusal(circuit, picture: (dot, extent)) == .unclear)
        let far = try #require(GeoBox(west: 1, south: 1, east: 2, north: 2))
        #expect(try Self.refusal(circuit, picture: (dot, far)) == .notCovered)
    }

    /// Positions that are no number are passed over, and a best lap with one is no lap to measure along.
    @Test func lapsWithNoNumberForAPlaceDoNotTrap() throws {
        let circuit = PaintedCircuit()
        let sound = circuit.session()
        func broken(_ lap: Int) -> TelemetrySession {
            let window = sound.laps[lap]
            let channels = sound.channels.values.map { channel -> Channel in
                guard channel.role == .latitude else { return channel }
                let values = zip(channel.times, channel.values).map { time, value in
                    time > window.start + 1 && time < window.start + 2 ? .nan : value
                }
                return Channel(
                    role: .latitude, name: "lat", unit: .degrees, times: channel.times, values: values)
            }
            return TelemetrySession(info: sound.info, channels: channels, laps: sound.laps)
        }
        let first = PaintedCircuit.profiles(of: broken(0))
        #expect(try Self.refusal(circuit, laps: first) == .noLap)
        let other = PaintedCircuit.profiles(of: broken(2))
        #expect(other.count == 6 && other[2].latitude?.contains(where: \.isNaN) == true)
        #expect(try Self.refusal(circuit, laps: other) == nil)
        #expect(try Self.refusal(circuit, laps: Array(other[2...])) == .noLap)
    }

    @Test func everyRefusalHasWords() {
        for refusal in EdgeMeasurement.Refusal.allCases {
            #expect(refusal.explanation.hasSuffix(".") && refusal.explanation.count > 40)
        }
    }

    // MARK: - What is kept

    @Test func theEdgesSayWhichPhotoAndWhatIsInDoubt() throws {
        let circuit = PaintedCircuit(paint: { along, right, colour in
            along > 70 && along < 150 && right > 0 ? PaintedCircuit.tarmac : colour
        })
        let (pixels, extent) = try circuit.picture()
        let session = circuit.session()
        let laps = PaintedCircuit.profiles(of: session)
        let now = Date(timeIntervalSince1970: 1_781_395_200)
        let edges = try EdgeMeasurement.measure(
            pixels, covering: extent, credit: "USGS NAIP, 2022", along: .init(reference: laps[0], all: laps), now: now
        ).get()
        #expect(edges.source == .init(kind: .aerialPhoto, detail: "USGS NAIP, 2022"))
        #expect(edges.measured == now && !edges.adjustedByHand)
        #expect(edges.left.count == 180 && edges.right.count == 180)
        #expect(edges.uncertain.count == 1 && edges.uncertain.first?.side == .right)
        // Read along another lap, they are where they were, in doubt where they were.
        let read = try #require(EdgeOffsets.read(edges, reference: laps[3], laps: laps))
        let found = Self.compare(read, with: circuit)
        #expect(Self.worst(found) < Self.near && Self.isInDoubt(found, .right, from: 74, to: 146, reach: 16))
        // And the road is built at them.
        let road = try #require(TrackModel.make(reference: laps[3], laps: laps, edges: edges))
        let off = zip(road.samples, read.left).map { abs($0.leftWidth - $1.offset) }
        #expect((off.max() ?? 1) < 0.2, "the road's left edge is \(off.max() ?? 1) m off")
    }
}
