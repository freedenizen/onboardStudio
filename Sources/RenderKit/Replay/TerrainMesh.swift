import Foundation
import TelemetryKit
import simd

/// The ground a circuit's aerial photo is laid on (#918): a grid over what the photo covers, as high as
/// the road is where the road is and, between and beyond, as high as the road nearest to it. The logger
/// measured the road's height and nothing else, so a bank or a cutting beside it is not there.
///
/// It stays under the road everywhere, and comes down to the flat ground's level at the photo's border,
/// so the photo ends in the plain and not at a cliff.
public struct TerrainMesh: Sendable {
    public struct Options: Sendable, Hashable {
        /// Metres between the grid's lines, on a circuit that is not too large for it.
        public var cellMeters: Double = 9
        /// The most cells to a side; the cells of a larger place are larger.
        public var maximumCells: Int = 256
        /// How far under the road the ground is kept, so that the two are never drawn through each other.
        public var dropMeters: Double = 0.15
        /// The least there may be between the road and the photo's border. A photo that comes closer, or
        /// does not reach all of the road, is another place's or another configuration's, and is not used.
        public var minimumMargin: Double = 40
        /// The widest the band is in which the ground comes down and the photo fades.
        public var maximumBand: Double = 200

        public init() {}
    }

    /// The picture's top row is north: its v is 0 along the north side and 1 along the south.
    public let mesh: MeshArrays
    /// Metres from the border inwards over which the ground comes down and the photo should fade.
    public let bandMeters: Double
    /// The width and height of what is covered, in metres east and north.
    public let size: SIMD2<Double>
    private let grid: Grid

    /// How high the ground is at (east, north), on the triangle that is drawn there; `nil` beyond the photo.
    public func height(at point: SIMD2<Double>) -> Double? { grid.height(at: point) }

    /// `southWest` and `northEast` are the photo's corners in the track's plane, `level` the height of the
    /// flat ground round it. `nil` when the photo does not reach round the whole road.
    public static func make(
        track: TrackModel, southWest: SIMD2<Double>, northEast: SIMD2<Double>, level: Double,
        options: Options = Options()
    ) -> TerrainMesh? {
        let size = northEast - southWest
        guard size.x.isFinite, size.y.isFinite, size.x > 0, size.y > 0, !track.samples.isEmpty else { return nil }
        let under = roadPoints(of: track)
        let margin = under.reduce(Double.infinity) { nearest, point in
            min(
                nearest, point.x - southWest.x, point.y - southWest.y, northEast.x - point.x, northEast.y - point.y)
        }
        guard margin >= options.minimumMargin else { return nil }
        let band = min(margin - options.minimumMargin / 2, options.maximumBand)
        var grid = Grid(southWest: southWest, size: size, options: options)
        grid.raise(to: heightSources(of: track), drop: options.dropMeters)
        grid.ease(to: level, over: band)
        // The road is inside the band, so what the easing did does not reach it.
        for point in under { grid.keep(under: point.z - options.dropMeters, at: SIMD2(point.x, point.y)) }
        return TerrainMesh(mesh: grid.mesh(), bandMeters: band, size: size, grid: grid)
    }

    /// Where the road and its kerbs are, close enough together that the ground cannot come up between.
    private static func roadPoints(of track: TrackModel) -> [SIMD3<Double>] {
        let samples = track.samples
        var points: [SIMD3<Double>] = []
        let across = 8
        func row(_ sample: TrackModel.Sample) -> [SIMD3<Double>] {
            let band = RoadMesh.Band(side: nil, inset: 0, outset: 0)
            let (left, right) = RoadMesh.edges(of: sample, band: band)
            let width = sample.leftWidth + sample.rightWidth
            let kerb = width > 0 ? (right - left) / width * KerbMesh.width : SIMD3()
            return (0...across).map { step in
                left - kerb + (right - left + kerb * 2) * (Double(step) / Double(across))
            }
        }
        let rows = samples.map(row)
        for index in rows.indices {
            let next = rows[(index + 1) % rows.count]
            points += rows[index]
            // Halfway to the next sample, on the road as it is drawn.
            points += zip(rows[index], next).map { ($0 + $1) / 2 }
        }
        return points
    }

    /// The road's line, thinned to what the ground's height needs.
    private static func heightSources(of track: TrackModel) -> [SIMD3<Double>] {
        let step = max(Int((Double(track.samples.count) / 1_000).rounded(.up)), 1)
        return stride(from: 0, to: track.samples.count, by: step).map { track.samples[$0].position }
    }
}

/// Heights on a regular grid, south-west corner first, then east, then north.
private struct Grid: Sendable {
    let southWest: SIMD2<Double>
    let size: SIMD2<Double>
    let columns: Int
    let rows: Int
    var heights: [Double]

    init(southWest: SIMD2<Double>, size: SIMD2<Double>, options: TerrainMesh.Options) {
        self.southWest = southWest
        self.size = size
        func cells(_ side: Double) -> Int {
            min(max(Int((side / options.cellMeters).rounded(.up)), 2), max(options.maximumCells, 2))
        }
        columns = cells(size.x)
        rows = cells(size.y)
        heights = [Double](repeating: 0, count: (columns + 1) * (rows + 1))
    }

    private var cell: SIMD2<Double> { SIMD2(size.x / Double(columns), size.y / Double(rows)) }
    private func index(_ column: Int, _ row: Int) -> Int { row * (columns + 1) + column }
    private func place(_ column: Int, _ row: Int) -> SIMD2<Double> {
        southWest + SIMD2(Double(column), Double(row)) * cell
    }

    /// Every point's height from `sources`, each counting by the inverse cube of its distance: near the road
    /// that is the road's own height there, and between two legs of it it goes from one to the other.
    mutating func raise(to sources: [SIMD3<Double>], drop: Double) {
        for row in 0...rows {
            for column in 0...columns {
                let here = place(column, row)
                var total = 0.0
                var weights = 0.0
                for source in sources {
                    let dx = source.x - here.x
                    let dy = source.y - here.y
                    // Half a metre added, so a source right here is not a division by nothing.
                    let square = dx * dx + dy * dy + 0.25
                    let weight = 1 / (square * square.squareRoot())
                    total += source.z * weight
                    weights += weight
                }
                heights[index(column, row)] = (weights > 0 ? total / weights : 0) - drop
            }
        }
    }

    /// Brings the heights down to `level` at the border, over the `band` metres inside it.
    mutating func ease(to level: Double, over band: Double) {
        for row in 0...rows {
            for column in 0...columns {
                let at = SIMD2(Double(column), Double(row)) * cell
                let fromBorder = min(at.x, at.y, size.x - at.x, size.y - at.y)
                let part = min(max(fromBorder / band, 0), 1)
                let inside = part * part * (3 - 2 * part)
                heights[index(column, row)] = level + (heights[index(column, row)] - level) * inside
            }
        }
    }

    /// The corners of the triangle `point` is in, and each one's share in the height there. The triangles
    /// are those `mesh` makes: each cell is cut from its south-west corner to its north-east one.
    private func corners(at point: SIMD2<Double>) -> [(index: Int, share: Double)] {
        let at = (point - southWest) / cell
        let column = min(max(Int(at.x), 0), columns - 1)
        let row = min(max(Int(at.y), 0), rows - 1)
        let part = SIMD2(at.x - Double(column), at.y - Double(row))
        let other = part.x >= part.y ? index(column + 1, row) : index(column, row + 1)
        let (far, near) = (min(part.x, part.y), max(part.x, part.y))
        return [(index(column, row), 1 - near), (other, near - far), (index(column + 1, row + 1), far)]
    }

    func height(at point: SIMD2<Double>) -> Double? {
        let at = point - southWest
        guard at.x >= 0, at.y >= 0, at.x <= size.x, at.y <= size.y else { return nil }
        return corners(at: point).reduce(0) { $0 + heights[$1.index] * $1.share }
    }

    /// Lowers the triangle `point` is in until the ground there is no higher than `height`. Nothing is
    /// ever raised, so what one point asked for holds after the next.
    mutating func keep(under height: Double, at point: SIMD2<Double>) {
        let corners = corners(at: point)
        let excess = corners.reduce(-height) { $0 + heights[$1.index] * $1.share }
        guard excess > 0 else { return }
        // Each corner by its own say in the height here: the least change that brings the ground down.
        let shares = corners.reduce(0) { $0 + $1.share * $1.share }
        for (corner, share) in corners { heights[corner] -= excess * share / shares }
    }

    func mesh() -> MeshArrays {
        var mesh = MeshArrays()
        mesh.positions.reserveCapacity(heights.count)
        mesh.normals.reserveCapacity(heights.count)
        mesh.uvs.reserveCapacity(heights.count)
        for row in 0...rows {
            for column in 0...columns {
                let at = place(column, row)
                mesh.positions.append(SceneCoordinates.vector(SIMD3(at.x, at.y, heights[index(column, row)])))
                mesh.normals.append(normal(column, row))
                mesh.uvs.append(
                    SIMD2(Float(Double(column) / Double(columns)), Float(1 - Double(row) / Double(rows))))
            }
        }
        mesh.indices.reserveCapacity(columns * rows * 6)
        for row in 0..<rows {
            for column in 0..<columns {
                let southWest = UInt32(index(column, row))
                let southEast = UInt32(index(column + 1, row))
                let northWest = UInt32(index(column, row + 1))
                let northEast = UInt32(index(column + 1, row + 1))
                mesh.indices += [southWest, southEast, northEast, southWest, northEast, northWest]
            }
        }
        return mesh
    }

    private func normal(_ column: Int, _ row: Int) -> SIMD3<Float> {
        let (west, east) = (max(column - 1, 0), min(column + 1, columns))
        let (south, north) = (max(row - 1, 0), min(row + 1, rows))
        let east1 = (heights[index(east, row)] - heights[index(west, row)]) / (Double(east - west) * cell.x)
        let north1 = (heights[index(column, north)] - heights[index(column, south)]) / (Double(north - south) * cell.y)
        return SceneCoordinates.vector(simd_normalize(SIMD3(-east1, -north1, 1)))
    }
}
