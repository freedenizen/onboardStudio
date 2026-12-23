import Foundation
import ProjectModel
import TelemetryKit

/// Measures where a circuit's tarmac ends from its aerial photo (#918).
///
/// No rule for the colour of tarmac holds from one circuit to the next, or from one end of a circuit to
/// the other. So tarmac is whatever looks like the pixels under the driver's own laps, learned afresh
/// every few metres. All the places along a side are then decided together, each where the photo says the
/// tarmac ends and no two neighbours far apart, which bridges a patch, a shadow or a painted line.
///
/// Where other tarmac adjoins the track, or a shadow lies over its edge, the photo has a clear edge that is
/// not the track's. Such a stretch is held to what the road does either side of it, and marked for somebody
/// to look at. So is one where the photo has the edge well inside where the laps went.
///
/// Pure, and seconds of work on a long session: for another thread.
public enum EdgeMeasurement {
    public struct Options: Sendable, Hashable {
        /// A lap's pixels further from the line than this are off the road, metres.
        public var calibrationReach = 12.0
        /// How far along the track the two learned colours are gathered from: the general one, and the one
        /// that knows a resurfaced patch.
        public var widerColour = 60.0
        public var nearerColour = 12.0
        /// Fewer pixels than these say nothing of a colour.
        public var widerPixels = 20
        public var nearerPixels = 8
        /// How much of the pixels nearest the usual colour the spread is taken from.
        public var colourShare = 0.8
        /// Added to the spread, levels squared, so that an even surface is not an impossible standard.
        public var colourFloor = 9.0
        /// How many spreads from the colour a pixel is surely tarmac within, and surely not beyond.
        public var surelyTarmac = 2.5
        public var surelyNot = 4.5
        /// Metres between the places looked at across the road, and how far out they go.
        public var sampleMeters = 0.3
        public var reachMeters = 24.0
        /// How much of what lies just beyond an edge counts against it being one.
        public var beyondMeters = 3.0
        /// No edge is nearer the line than this.
        public var nearestEdge = 1.0
        /// What a metre's difference between neighbouring places costs.
        public var stepCost = 2.0
        /// The least difference in likeness across an edge that can be trusted.
        public var leastCertainty = 0.4
        /// How many times the circuit's usual width a road may be before it is taken for two.
        public var widestRoad = 1.6
        /// A road wider or narrower than it usually is within so far either way, by as much as these, has
        /// followed something beside it or a shadow; when it gets so by a step between a couple of places.
        /// More for wider: a strip of tarmac at the exit of a corner is two or three metres, and the road's.
        public var longestDetour = 100.0
        public var leastWider = 3.5
        public var leastNarrower = 3.0
        public var stepMeters = 1.5
        /// An edge no further than this from where it would be carried on is not in doubt.
        public var agreement = 1.0
        /// How far inside the space the laps took an edge may be and still be believed, metres. That space has half a
        /// car on either side, and a car is driven with a wheel over the edge, on a kerb; on top of that come the GPS,
        /// a metre or so different from one session to the next, and where the photo lies on the ground.
        public var lapTolerance = 2.5
        /// How many of the laps that could be laid on the line, as a share of them, must have been near each other for the
        /// road to reach as far as they went, and never fewer than two. The more laps there are, the likelier it is that
        /// two left the road at one place.
        public var lapsAgreeing = 0.05
        /// A lap slower than this share of its session's best pace, over a stretch of so many metres, was in the pit lane
        /// or as good as: it does not say where the road is.
        public var pitPace = 0.5
        public var pitStretch = 100.0
        public var smoothingMeters = 12.0
        /// An uncertain stretch longer than this is left out: Replay's estimate is the better guess. Not one that is
        /// uncertain because the laps contradict the photo, which is held at them; nor one where the edge is within
        /// `lapTolerance` of where they went along this share of it.
        public var longestUncertain = 300.0
        public var leastBorneOut = 0.75
        /// How much of the edges, both sides together, the photo itself must show.
        public var leastCertain = 0.6
        /// How much of the lap must be on the photo, and have a colour to go by.
        public var leastCovered = 0.95
        public var leastCalibrated = 0.6

        public init() {}
    }

    /// Why there is no result: better none than a guess.
    public enum Refusal: String, Error, Sendable, Codable, CaseIterable {
        /// The lap has no position to measure along.
        case noLap
        /// The lap runs off the photo.
        case notCovered
        /// Too few of the laps' positions are on the photo to say what the tarmac looks like.
        case tooFewPixels
        /// The photo does not show where most of the road ends.
        case unclear

        /// For the driver, as a sentence.
        public var explanation: String {
            switch self {
            case .noLap: "No session here has a complete lap with a position to measure the edges along."
            case .notCovered: "The aerial photo does not reach all the way round these laps."
            case .tooFewPixels:
                "Too little of these laps lies on the photo to tell what the track's surface looks like in it."
            case .unclear:
                "The photo does not show clearly enough where the track ends: trees or shadows may cover it, the "
                    + "surface may look like the ground beside it, or the photo may be older than the circuit."
            }
        }
    }

    /// The edges along the best of `laps`, of a picture that covers `extent`.
    public static func measure(
        _ picture: PicturePixels, covering extent: GeoBox, credit: String, along laps: Laps,
        options: Options = Options(), now: Date = Date()
    ) -> Result<TrackEdges, Refusal> {
        offsets(on: picture, covering: extent, along: laps, options: options).flatMap { found in
            let source = TrackEdges.Source(kind: .aerialPhoto, detail: credit)
            guard let edges = found.edges(source: source, measured: now), !edges.left.isEmpty, !edges.right.isEmpty
            else { return .failure(.unclear) }
            return .success(edges)
        }
    }

    /// The same as metres from the lap's line.
    static func offsets(
        on picture: PicturePixels, covering extent: GeoBox, along laps: Laps, options: Options = Options()
    ) -> Result<EdgeOffsets, Refusal> {
        guard let line = EdgeLine(reference: laps.reference, laps: laps.driven, agreeing: options.lapsAgreeing) else {
            return .failure(.noLap)
        }
        let photo = GroundPicture(picture: picture, extent: extent, plane: line.plane)
        let covered = line.points.filter { photo.colour(at: $0) != nil }.count
        guard Double(covered) >= options.leastCovered * Double(line.count) else { return .failure(.notCovered) }
        let surfaces = Surface.learned(from: laps.driven, along: line, on: photo, options: options)
        let calibrated = surfaces.filter { !$0.isEmpty }.count
        guard Double(calibrated) >= options.leastCalibrated * Double(line.count) else {
            return .failure(.tooFewPixels)
        }
        func side(_ side: TrackEdges.Side) -> EdgeSearch.Side {
            EdgeSearch(options: options, isClosed: line.isClosed).edge(
                along: line.points.indices.map { index in
                    profile(on: photo, surface: surfaces[index], options: options) { line.point(side, $0, at: index) }
                })
        }
        var road = MeasuredRoad(
            line: line, left: side(.left), right: side(.right), lapsAreSound: laps.areSound, options: options)
        // Asked before the edges found are doubted for where they are: other tarmac beside the road is for a
        // person to look at, and no fault of the photo's.
        guard road.certainShare >= options.leastCertain else { return .failure(.unclear) }
        road.findDetours()
        road.findAdjoiningTarmac()
        road.findEdgesInsideTheLaps()
        road.joinDoubts()
        road.findWhatTheLapsAgreeWith()
        road.holdInUncertainStretches()
        return .success(road.offsets())
    }

    /// How like tarmac each place across the road is, from the line outwards; `place` is so many metres out.
    private static func profile(
        on photo: GroundPicture, surface: [Surface], options: Options, place: (Double) -> SIMD2<Double>
    ) -> [Float] {
        let count = Int(((options.reachMeters + options.beyondMeters) / options.sampleMeters).rounded())
        return (0..<max(count, 1)).map { step in
            // Off the photo there is no tarmac; with no colour to go by, nothing is said.
            guard let colour = photo.colour(at: place((Double(step) + 0.5) * options.sampleMeters)) else { return 0 }
            return surface.isEmpty ? 0.5 : Float(Surface.likeness(of: colour, to: surface, options: options))
        }
    }
}

/// A picture read by metres on a track's plane. Its pixels are as many degrees both ways and not as many
/// metres, so nothing here counts in pixels.
struct GroundPicture {
    let picture: PicturePixels
    let extent: GeoBox
    let plane: TrackModel.Plane

    /// Red, green and blue at a place, 0 to 255; `nil` off the picture or where it has nothing.
    func colour(at point: SIMD2<Double>) -> SIMD3<Double>? {
        let place = plane.coordinate(at: point)
        let x = (place.longitude - extent.west) / (extent.east - extent.west) * Double(picture.width)
        let y = (extent.north - place.latitude) / (extent.north - extent.south) * Double(picture.height)
        // Also false of a place that is no number.
        guard x >= 0, y >= 0, x < Double(picture.width), y < Double(picture.height) else { return nil }
        let start = (Int(y) * picture.width + Int(x)) * 4
        guard start + 3 < picture.bytes.count, picture.bytes[start + 3] >= 128 else { return nil }
        return SIMD3(
            Double(picture.bytes[start]), Double(picture.bytes[start + 1]), Double(picture.bytes[start + 2]))
    }
}
