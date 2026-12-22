import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit

/// The road where it is on this map.
struct TrackMapRoad {
    struct Place {
        var left: CGPoint
        var right: CGPoint
        var time: Double
        var middle: CGPoint { CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2) }
        var width: Double { hypot(right.x - left.x, right.y - left.y) }
    }

    var pieces: [[Place]]
    /// How wide an edge's line is, outside the tarmac.
    var edgeWidth: Double
    /// The stretches of the trace that are not on it.
    var lines: [Range<Int>]

    /// Half its width with its edges, at the widest it is drawn.
    var halfWidth: Double { (pieces.joined().map(\.width).max() ?? 0) / 2 + edgeWidth }

    /// The two sides of the road at a place of the lap; `nil` where there is none.
    func across(
        at boundary: LapComparison.LapPoint, _ projection: TrackProjection, _ bounds: CGRect
    ) -> (CGPoint, CGPoint)? {
        let at = projection.point(latitude: boundary.latitude, longitude: boundary.longitude, in: bounds)
        let nearest = pieces.joined().min {
            hypot($0.middle.x - at.x, $0.middle.y - at.y) < hypot($1.middle.x - at.x, $1.middle.y - at.y)
        }
        guard let nearest, hypot(nearest.middle.x - at.x, nearest.middle.y - at.y) <= nearest.width else {
            return nil
        }
        return (nearest.left, nearest.right)
    }
}

/// The track as a road of its true width, between the circuit's measured edges (#918).
///
/// The road is the outline where it is known: tarmac, with its edges in the colour the line would have
/// there, the sectors' included. Lines that say something of a lap — a channel's colours, gains and losses,
/// the reference's line, the other laps' — are drawn on it as they are without it. Where a side has not been
/// measured the line stays, and nothing estimated is drawn as tarmac.
extension TrackMapRenderer {
    /// A part of a lap, in metres round it, and how long that lap is: no two laps are quite the same length.
    struct LapStretch {
        var metres: ClosedRange<Double>
        var lapMeters: Double
    }

    /// The session's road, laid once however many maps draw it; `nil` when this map draws none.
    private func trackRoad() -> TrackRoad? {
        guard let edges, let session = context.sampler?.session else { return nil }
        return context.cache.value(for: "\(roadKey)|\(session.lapsFingerprint)") {
            TrackRoad(session: session, edges: edges)
        }
    }

    func roadOnMap(
        projection: TrackProjection, stretch: LapStretch?, bounds: CGRect, scale: Double
    ) -> TrackMapRoad? {
        guard let road = trackRoad() else { return nil }
        let least = params.roadLeastWidth * scale
        // A line's worth of colour in the two of them, and more where they are what tells the sectors apart.
        let edgeWidth = max(0.75, params.lineWidth * scale / (params.colorBySector ? 2 : 3))
        let pieces = shown(road.pieces, of: road, in: stretch, projection: projection).map { piece in
            piece.map { place in
                Self.widened(
                    TrackMapRoad.Place(
                        left: projection.point(
                            latitude: place.left.latitude, longitude: place.left.longitude, in: bounds),
                        right: projection.point(
                            latitude: place.right.latitude, longitude: place.right.longitude, in: bounds),
                        time: place.time),
                    // The edges' lines are part of what is seen of it.
                    toAtLeast: max(1, least - 2 * edgeWidth))
            }
        }
        guard !pieces.isEmpty else { return nil }
        let key = context.cacheKey("\(roadKey)|\(params.trace)|lines", size: .zero)
        let lines =
            stretch == nil
            ? context.cache.value(for: key) { Self.lines(of: projection, besides: road) }
            : Self.lines(of: projection, besides: road)
        return TrackMapRoad(pieces: pieces, edgeWidth: edgeWidth, lines: lines ?? projection.segments)
    }

    /// The pieces within `stretch`, found on the road by the ends of the trace: the same place is not as far
    /// round every lap.
    private func shown(
        _ pieces: [[TrackRoad.Place]], of road: TrackRoad, in stretch: LapStretch?, projection: TrackProjection
    ) -> [[TrackRoad.Place]] {
        guard let stretch, stretch.lapMeters > 0, let first = projection.points.first,
            let last = projection.points.last
        else { return pieces }
        func distance(_ point: (x: Double, y: Double), _ metres: Double) -> Double {
            let at = projection.basis.unproject(x: point.x, y: point.y)
            return road.distance(
                of: GeoPoint(latitude: at.latitude, longitude: at.longitude),
                around: metres / stretch.lapMeters * road.lengthMeters)
        }
        let (from, to) = (distance(first, stretch.metres.lowerBound), distance(last, stretch.metres.upperBound))
        let length = road.lengthMeters
        return pieces.flatMap { piece in
            piece.split { place in
                // A stretch near the start/finish line can begin before it or end after it.
                ![-length, 0, length].contains { (from...max(from, to)).contains(place.distance + $0) }
            }.map(Array.init).filter { $0.count > 1 }
        }
    }

    /// `place` moved apart about its middle until it is `least` wide.
    static func widened(_ place: TrackMapRoad.Place, toAtLeast least: Double) -> TrackMapRoad.Place {
        let width = place.width
        guard width < least, width > 1e-6 else { return place }
        let (middle, half) = (place.middle, least / 2)
        let across = CGPoint(x: (place.right.x - place.left.x) / width, y: (place.right.y - place.left.y) / width)
        var wide = place
        wide.left = CGPoint(x: middle.x - across.x * half, y: middle.y - across.y * half)
        wide.right = CGPoint(x: middle.x + across.x * half, y: middle.y + across.y * half)
        return wide
    }

    /// The stretches of the trace where the car was not on `road`, each a point longer at either end so that
    /// the line runs onto it.
    static func lines(of projection: TrackProjection, besides road: TrackRoad) -> [Range<Int>] {
        projection.segments.flatMap { segment -> [Range<Int>] in
            let off = segment.map { index in
                let at = projection.basis.unproject(x: projection.points[index].x, y: projection.points[index].y)
                return !road.covers(GeoPoint(latitude: at.latitude, longitude: at.longitude))
            }
            var runs: [Range<Int>] = []
            var start: Int?
            for (offset, isOff) in (off + [false]).enumerated() {
                if isOff {
                    start = start ?? offset
                } else if let from = start {
                    let begin = segment.lowerBound + max(0, from - 1)
                    runs.append(begin..<min(segment.upperBound, segment.lowerBound + offset + 1))
                    start = nil
                }
            }
            return runs
        }
    }

    /// Each edge's line, and the tarmac over the inner half of it, so what shows is outside the road and the
    /// road is as wide as it is. Where two legs or a hairpin's own sides run into each other they are one
    /// tarmac with no line across it.
    func drawRoad(_ road: TrackMapRoad, in cg: CGContext) {
        cg.saveGState()
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        cg.setLineWidth(road.edgeWidth * 2)
        cg.setLineJoin(.round)
        cg.setLineCap(.butt)
        for piece in road.pieces {
            for run in sectorRuns(of: piece) {
                cg.setStrokeColor(colour(ofSector: run.sector).cgColor)
                stroke(piece[run.range].map(\.left), in: cg)
                stroke(piece[run.range].map(\.right), in: cg)
            }
        }
        let tarmac = CGMutablePath()
        for piece in road.pieces { Self.add(piece, to: tarmac) }
        if params.roadColor.alpha < 1 {
            cg.setBlendMode(.clear)
            cg.addPath(tarmac)
            cg.fillPath()
            cg.setBlendMode(.normal)
        }
        cg.setFillColor(params.roadColor.cgColor)
        cg.addPath(tarmac)
        cg.fillPath()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// The tarmac from each place to the next, every triangle of it the same way round: inside a tight bend
    /// one edge doubles back, and a single outline would cancel itself there and leave a hole.
    private static func add(_ piece: [TrackMapRoad.Place], to path: CGMutablePath) {
        func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            let turn = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            path.addLines(between: turn >= 0 ? [a, b, c] : [a, c, b])
            path.closeSubpath()
        }
        for (from, to) in zip(piece, piece.dropFirst()) {
            triangle(from.left, from.right, to.right)
            triangle(from.left, to.right, to.left)
        }
    }

    /// Runs of places in one sector, meeting at the place where one ends; one run of no sector when sectors
    /// are not coloured.
    private func sectorRuns(of piece: [TrackMapRoad.Place]) -> [(range: Range<Int>, sector: Int)] {
        guard params.colorBySector, let session = context.sampler?.session, let layout = session.sectors?.layout
        else { return [(piece.indices, -1)] }
        let sectors = piece.map { Sectors.sectorIndices(at: [$0.time], layout: layout, session: session)[0] ?? -1 }
        var runs: [(range: Range<Int>, sector: Int)] = []
        var start = 0
        for index in 1...piece.count where index == piece.count || sectors[index] != sectors[start] {
            runs.append((start..<min(index + 1, piece.count), sectors[start]))
            start = index
        }
        return runs
    }
}
