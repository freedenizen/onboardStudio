import Foundation
import ProjectModel
import TelemetryKit

@testable import MediaKit

/// An invented circuit whose edges are known, painted as an aerial photo of it would be (#918): two
/// straights and two half-turns to the right, with laps driven round it.
struct PaintedCircuit {
    typealias Colour = SIMD3<Double>
    static let tarmac = Colour(112, 112, 116)
    static let tan = Colour(176, 156, 124)
    static let green = Colour(88, 118, 66)

    static let straight = 220.0
    static let radius = 45.0
    static var length: Double { 2 * straight + 2 * .pi * radius }
    static let plane = TrackModel.Plane(latitude0: 39.5, longitude0: -122.3)
    /// Metres from north to south in a pixel, the photos' own.
    static let pixel = 0.6

    /// Half the road's width at a distance round it.
    var halfWidth: (_ along: Double) -> Double = { 6 + sin($0 / PaintedCircuit.length * 6 * .pi) }
    var ground = tan
    /// Paints over what is there: the distance round, the metres right of the road's middle, the colour.
    var paint: (_ along: Double, _ right: Double, _ colour: Colour) -> Colour = { $2 }
    /// How far the levels wander either way from one pixel to the next.
    var noise = 9.0
    /// The laps as they were logged are this far east and north of where they were driven.
    var gpsError = SIMD2(0.0, 0.0)

    // MARK: - Where things are

    /// The place `right` metres right of the road's middle.
    static func point(at along: Double, right: Double) -> SIMD2<Double> {
        let wrapped = along - (along / length).rounded(.down) * length
        let turn = Double.pi * radius
        let out = radius - right  // To the right is inwards, all the way round.
        switch wrapped {
        case ..<straight: return SIMD2(wrapped - straight / 2, out)
        case ..<(straight + turn):
            let angle = (wrapped - straight) / radius
            return SIMD2(straight / 2 + out * sin(angle), out * cos(angle))
        case ..<(2 * straight + turn): return SIMD2(straight / 2 - (wrapped - straight - turn), -out)
        default:
            let angle = (wrapped - 2 * straight - turn) / radius
            return SIMD2(-straight / 2 - out * sin(angle), -out * cos(angle))
        }
    }

    /// The distance round and the metres right of the middle of a place.
    static func whereabouts(of point: SIMD2<Double>) -> (along: Double, right: Double) {
        let turn = Double.pi * radius
        if abs(point.x) <= straight / 2 {
            return point.y >= 0
                ? (point.x + straight / 2, radius - point.y)
                : (straight + turn + straight / 2 - point.x, radius + point.y)
        }
        let from = SIMD2(abs(point.x) - straight / 2, point.y)
        let right = radius - (from * from).sum().squareRoot()
        return point.x > 0
            ? (straight + atan2(from.x, from.y) * radius, right)
            : (2 * straight + turn + atan2(from.x, -from.y) * radius, right)
    }

    // MARK: - The photo

    func picture(margin: Double = 34) throws -> (pixels: PicturePixels, extent: GeoBox) {
        let half = SIMD2(Self.straight / 2 + Self.radius + margin, Self.radius + margin)
        let southWest = Self.plane.coordinate(at: -half)
        let northEast = Self.plane.coordinate(at: half)
        // As many degrees to a pixel both ways, as the service has them.
        let degrees = Self.pixel / Self.plane.metersPerDegreeLatitude
        let width = Int(((northEast.longitude - southWest.longitude) / degrees).rounded())
        let height = Int(((northEast.latitude - southWest.latitude) / degrees).rounded())
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let place = Self.plane.point(
                    latitude: northEast.latitude - (Double(y) + 0.5) * degrees,
                    longitude: southWest.longitude + (Double(x) + 0.5) * degrees)
                let (along, right) = Self.whereabouts(of: place)
                let isRoad = abs(right) <= halfWidth(along)
                let colour = paint(along, right, isRoad ? Self.tarmac : ground)
                for channel in 0..<3 {
                    let grain = Self.grain(x, y, channel) * noise + Self.grain(x, y, 7) * noise / 2
                    bytes.append(UInt8(min(max(colour[channel] + grain, 0), 255)))
                }
                bytes.append(255)
            }
        }
        guard
            let extent = GeoBox(
                west: southWest.longitude, south: southWest.latitude,
                east: southWest.longitude + Double(width) * degrees,
                north: southWest.latitude + Double(height) * degrees)
        else { throw CocoaError(.coderInvalidValue) }
        return (PicturePixels(width: width, height: height, bytes: bytes), extent)
    }

    /// −1 to 1, the same every time for a pixel.
    private static func grain(_ x: Int, _ y: Int, _ channel: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: x &* 73_856_093 ^ y &* 19_349_663 ^ channel &* 83_492_791)
        value = (value ^ (value >> 30)) &* 0xbf58_476d_1ce4_e5b9
        value = (value ^ (value >> 27)) &* 0x94d0_49bb_1331_11eb
        return Double((value ^ (value >> 31)) % 2_001) / 1_000 - 1
    }

    // MARK: - The laps

    /// A lap that is not like the others: into the pits, or out of them.
    struct OddLap {
        /// Metres right of the middle of the road at a distance round.
        var right: (_ along: Double) -> Double
        /// Its pace there, as a share of the others'.
        var pace: (_ along: Double) -> Double = { _ in 1 }
    }

    /// `count` laps spread over the road, each wandering across it, the first the quickest; about `line`,
    /// metres right of the middle at a distance round. Those of the numbers in `odd` are driven as it says instead,
    /// and are slower.
    func session(
        laps count: Int = 6, from start: Double = 0, driving distance: Double = length, spread: Double = 3,
        about line: (_ along: Double) -> Double = { _ in 0 }, odd: [Int: OddLap] = [:]
    ) -> TelemetrySession {
        var times: [Double] = []
        var latitudes: [Double] = []
        var longitudes: [Double] = []
        var distances: [Double] = []
        var laps: [Lap] = []
        var travelled = 0.0
        for lap in 0..<count {
            let begins = times.count
            let across = count > 1 ? (Double(lap) / Double(count - 1) * 2 - 1) * spread * 0.6 : 0
            let steps = Int(distance / 1.5)
            for step in 0...steps {
                let along = start + Double(step) / Double(steps) * distance
                let phase = (along / Self.length * Double(2 + lap % 3) + Double(lap) * 0.31) * 2 * .pi
                let middle = odd[lap + 1]?.right(along) ?? line(along)
                let right = middle + across + spread * 0.4 * sin(phase)
                let place = Self.plane.coordinate(at: Self.point(at: along, right: right) + gpsError)
                if times.count > begins { travelled += distance / Double(steps) }
                // The first lap is the quickest, or the second where the first is an odd one.
                let isSlow = lap > (odd[1] == nil ? 0 : 1) || odd[lap + 1] != nil
                times.append((times.last ?? 0) + (0.05 + (isSlow ? 0.001 : 0)) / (odd[lap + 1]?.pace(along) ?? 1))
                latitudes.append(place.latitude)
                longitudes.append(place.longitude)
                distances.append(travelled)
            }
            laps.append(Lap(number: lap + 1, start: times[begins], end: times[times.count - 1], isComplete: true))
        }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "synthetic"),
            channels: [
                Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: latitudes),
                Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: longitudes),
                Channel(role: .distance, name: "d", unit: .meters, times: times, values: distances),
            ], laps: laps)
    }

    static func profiles(of session: TelemetrySession) -> [LapProfile] {
        session.laps.compactMap { LapProfile(lap: $0, in: session) }
    }
}
