import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit
import simd

/// A circuit's aerial photo made ready to be the replay's ground (#918): the terrain it lies on and the
/// picture, faded into the plain ground's colour at its border. Making it is work for another thread;
/// `TrackScene` only puts it in the scene.
public struct AerialGround: @unchecked Sendable {
    /// Told apart from another ground without comparing pictures.
    let id = UUID()
    public let terrain: TerrainMesh
    public let picture: CGImage

    /// How far under the lowest of the road the replay's flat ground is.
    static let flatGroundDrop = 0.2

    /// `nil` when the photo does not reach round the whole road, or there is no memory for the picture.
    public static func make(
        photo: MapBackground, track: TrackModel, style: ReplayStyle = ReplayStyle(),
        options: TerrainMesh.Options = TerrainMesh.Options()
    ) -> AerialGround? {
        let low = track.samples.map(\.position.z).min() ?? 0
        let (southWest, northEast) = (photo.southWest, photo.northEast)
        guard
            let terrain = TerrainMesh.make(
                track: track,
                southWest: track.plane.point(latitude: southWest.latitude, longitude: southWest.longitude),
                northEast: track.plane.point(latitude: northEast.latitude, longitude: northEast.longitude),
                level: low - flatGroundDrop, options: options),
            let picture = faded(
                photo.image, into: style.ground,
                band: SIMD2(terrain.bandMeters / terrain.size.x, terrain.bandMeters / terrain.size.y))
        else { return nil }
        return AerialGround(terrain: terrain, picture: picture)
    }

    /// `image` over `color`, less and less of it over the last `band` (a fraction of the width and of the
    /// height) to each side. Where the photo itself has nothing, `color` shows.
    static func faded(_ image: CGImage, into color: RGBAColor, band: SIMD2<Double>) -> CGImage? {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let mask = mask(band: band)
        else { return nil }
        context.setFillColor(color.cgColor)
        context.fill(rect)
        context.interpolationQuality = .high
        context.clip(to: rect, mask: mask)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    /// White where the photo shows and black at the border, as small as a smooth ramp can be.
    private static func mask(band: SIMD2<Double>) -> CGImage? {
        let side = 256
        func ramp(_ step: Int, _ band: Double) -> Double {
            let place = Double(step) / Double(side - 1)
            let part = min(max(min(place, 1 - place) / max(band, 0.000_1), 0), 1)
            return part * part * (3 - 2 * part)
        }
        let across = (0..<side).map { ramp($0, band.x) }
        let down = (0..<side).map { ramp($0, band.y) }
        let bytes = down.flatMap { row in across.map { UInt8((min($0, row) * 255).rounded()) } }
        return CGDataProvider(data: Data(bytes) as CFData).flatMap { provider in
            CGImage(
                width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}

extension MapBackground {
    /// Where the picture's south-west and north-east corners are.
    var southWest: GeoPoint {
        GeoPoint(
            latitude: request.centerLatitude - (Double(image.height) - centerPoint.y) / pixelsPerDegreeLatitude,
            longitude: request.centerLongitude - centerPoint.x / pixelsPerDegreeLongitude)
    }

    var northEast: GeoPoint {
        GeoPoint(
            latitude: request.centerLatitude + centerPoint.y / pixelsPerDegreeLatitude,
            longitude: request.centerLongitude + (Double(image.width) - centerPoint.x) / pixelsPerDegreeLongitude)
    }
}
