import Foundation
import TelemetryKit
import simd

/// What the track's surface looks like at a place, learned from the pixels under the laps driven there.
struct Surface {
    let colour: SIMD3<Double>
    /// The inverse of the spread, for distances counted in spreads.
    private let inverse: simd_double3x3

    /// The usual colour of `pixels`, and the spread of the share of them nearest it: a line painted across
    /// the road or a car in the picture is not what the surface looks like. `nil` for fewer than `least`.
    init?(_ pixels: [SIMD3<Double>], least: Int, options: EdgeMeasurement.Options) {
        guard pixels.count >= max(least, 1) else { return nil }
        func median(_ channel: Int) -> Double {
            var counts = [Int](repeating: 0, count: 256)
            for pixel in pixels { counts[min(max(Int(pixel[channel]), 0), 255)] += 1 }
            var seen = 0
            let level = counts.firstIndex { count in
                seen += count
                return seen * 2 >= pixels.count
            }
            return Double(level ?? 0)
        }
        let middle = SIMD3(median(0), median(1), median(2))
        let near = pixels.map { simd_distance_squared($0, middle) }.sorted()
        let limit = near[min(Int((Double(near.count) * options.colourShare).rounded(.up)), near.count) - 1]
        let kept = pixels.filter { simd_distance_squared($0, middle) <= limit }
        let mean = kept.reduce(SIMD3<Double>(), +) / Double(kept.count)
        var spread = simd_double3x3(diagonal: SIMD3(repeating: options.colourFloor))
        for pixel in kept {
            let off = pixel - mean
            spread += simd_double3x3(off * off.x, off * off.y, off * off.z) * (1 / Double(kept.count))
        }
        colour = middle
        inverse = spread.inverse
    }

    func distance(to pixel: SIMD3<Double>) -> Double {
        let off = pixel - colour
        return max(simd_dot(off, inverse * off), 0).squareRoot()
    }

    /// 1 for a pixel that looks like one of the `surfaces`, 0 for one that looks like none.
    static func likeness(of pixel: SIMD3<Double>, to surfaces: [Surface], options: EdgeMeasurement.Options) -> Double {
        let nearest = surfaces.map { $0.distance(to: pixel) }.min() ?? .infinity
        let part = (options.surelyNot - nearest) / max(options.surelyNot - options.surelyTarmac, 0.001)
        return min(max(part, 0), 1)
    }

    /// The surfaces at each station: how the road looks for a way either side of it, and how it looks right
    /// there. Empty where there are too few pixels.
    static func learned(
        from laps: [LapProfile], along line: EdgeLine, on photo: GroundPicture, options: EdgeMeasurement.Options
    ) -> [[Surface]] {
        var pixels = [[SIMD3<Double>]](repeating: [], count: line.count)
        for lap in laps {
            guard let latitudes = lap.latitude, let longitudes = lap.longitude else { continue }
            var walk = StationWalk(line: line, reach: options.calibrationReach)
            for (latitude, longitude) in zip(latitudes, longitudes) {
                let point = line.plane.point(latitude: latitude, longitude: longitude)
                guard point.x.isFinite, point.y.isFinite, let station = walk.nearest(to: point),
                    let colour = photo.colour(at: point)
                else { continue }
                pixels[station].append(colour)
            }
        }
        func gathered(at index: Int, within metres: Double) -> [SIMD3<Double>] {
            // Never the same station twice on a short loop.
            let reach = min(Int((metres / line.step).rounded()), (line.count - 1) / 2)
            return (-reach...reach).flatMap { line.station(index, movedBy: $0).map { pixels[$0] } ?? [] }
        }
        return line.points.indices.map { index in
            [
                Surface(gathered(at: index, within: options.widerColour), least: options.widerPixels, options: options),
                Surface(
                    gathered(at: index, within: options.nearerColour), least: options.nearerPixels, options: options),
            ].compactMap(\.self)
        }
    }
}

/// Finds the station nearest each place of a lap, looking first near the one before: a circuit runs back
/// beside itself, and the other leg can be the nearer.
private struct StationWalk {
    let line: EdgeLine
    let reach: Double
    private var last: Int?

    init(line: EdgeLine, reach: Double) {
        self.line = line
        self.reach = reach
    }

    /// `nil` for a place further than `reach` from every station.
    mutating func nearest(to point: SIMD2<Double>) -> Int? {
        let near = last.flatMap { last in best(of: (-5...15).compactMap { line.station(last, movedBy: $0) }, to: point)
        }
        last = near ?? best(of: Array(line.points.indices), to: point)
        return last
    }

    private func best(of stations: [Int], to point: SIMD2<Double>) -> Int? {
        let distances = stations.map { simd_distance_squared(line.points[$0], point) }
        guard let least = distances.min(), least <= reach * reach else { return nil }
        return distances.firstIndex(of: least).map { stations[$0] }
    }
}
