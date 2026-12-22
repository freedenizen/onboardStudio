import Foundation
import TelemetryKit

/// A circuit's aerial photo (#918), from the US Geological Survey's NAIP imagery: what to ask for,
/// how to read the answers, and when a photo already kept no longer reaches the laps.
///
/// Only a box round the circuit is sent. It is the space the laps took, 150 m wider on every side and
/// moved out to a thousandth of a degree (about 100 m), so it does not say where anybody drove. The
/// network request is the app's; this is the arithmetic.
public enum AerialPhotoLookup {
    /// What a kept photo says it came from.
    public static let source = "USGS NAIP"
    /// Where the pictures come from. They are in the public domain; the service asks to be named.
    public static let credit = "Aerial photos: USGS, USDA, The National Map"
    public static let creditURL = page(path: "/basemap/") ?? URL(filePath: "/")

    /// The one computer asked, and the only one a picture is then fetched from.
    static let host = "imagery.nationalmap.gov"
    private static let service = "/arcgis/rest/services/USGSNAIPImagery/ImageServer"

    /// How far beyond the laps the photo reaches: the runoff, the paddock, and room to fade out in.
    public static let paddingMeters = 150.0
    /// The box is moved out to a multiple of this many degrees.
    static let stepsPerDegree = 1_000.0
    /// How far beyond the laps a photo was fetched for later ones may run before it is fetched again.
    public static let toleranceMeters = 50.0
    /// Metres on the ground a pixel covers from north to south, near the pictures' own.
    public static let pixelMeters = 0.6
    /// The largest picture the service makes, in pixels a side.
    public static let maximumPixels = 4_000
    /// Laps that take more room than this are a road, or a GPS that lost its place: nothing is asked.
    public static let maximumSpanMeters = 15_000.0
    /// How far from its circuit's place a box may be: what `CircuitCatalog` recognises a circuit within.
    static let maximumDistanceMeters = 10_000.0
    /// A place with no photo is asked about again after this long.
    public static let askAgainAfter: TimeInterval = 30 * 86_400

    /// What the service has pictures of, roughly: the United States without Alaska and Hawaii.
    public static let coverage = GeoBox(checkedWest: -124.83, south: 24.48, east: -66.85, north: 49.58)

    public static func covers(_ box: GeoBox) -> Bool { coverage.contains(box) }

    public static func covers(_ circuit: Circuit) -> Bool {
        circuit.longitude > coverage.west && circuit.longitude < coverage.east && circuit.latitude > coverage.south
            && circuit.latitude < coverage.north
    }

    // MARK: - The box

    /// The space a session's laps took: every complete lap's, else every lap's, else the whole
    /// recording's. A thousandth of the positions may stick out at each side and be left out, as a GPS
    /// that jumps for a moment is not a lap. `nil` with no position, or one that never moved.
    public static func driven(in session: TelemetrySession) -> GeoBox? {
        guard let latitude = session[.latitude], let longitude = session[.longitude] else { return nil }
        let ended = session.laps.filter { $0.end != nil && $0.kind != .transit }
        let complete = ended.filter(\.isComplete)
        let windows = (complete.isEmpty ? ended : complete).map { $0.start...max($0.start, $0.end ?? $0.start) }
        func values(of channel: Channel, within limit: Double) -> [Double] {
            let known = zip(channel.times, channel.values).filter { $1.isFinite && abs($1) <= limit && $1 != 0 }
            let onLaps = known.filter { time, _ in windows.contains { $0.contains(time) } }
            return (onLaps.isEmpty ? known : onLaps).map(\.1).sorted()
        }
        let latitudes = values(of: latitude, within: 90)
        let longitudes = values(of: longitude, within: 180)
        guard !latitudes.isEmpty, !longitudes.isEmpty else { return nil }
        func ends(_ sorted: [Double]) -> (low: Double, high: Double) {
            let out = sorted.count / 1_000
            return (sorted[out], sorted[sorted.count - 1 - out])
        }
        let (south, north) = ends(latitudes)
        let (west, east) = ends(longitudes)
        return GeoBox(west: west, south: south, east: east, north: north)
    }

    /// The box to ask about for laps that took `laps` at `circuit`: `nil` when nothing should be
    /// asked, because the laps are not at that circuit, take too much room, or are outside coverage.
    public static func box(for laps: GeoBox, at circuit: Circuit) -> GeoBox? {
        guard laps.widthMeters <= maximumSpanMeters, laps.heightMeters <= maximumSpanMeters,
            let reach = laps.grown(by: maximumDistanceMeters), reach.west <= circuit.longitude,
            reach.east >= circuit.longitude, reach.south <= circuit.latitude, reach.north >= circuit.latitude,
            let padded = laps.grown(by: paddingMeters)
        else { return nil }
        let snapped = GeoBox(
            west: (padded.west * stepsPerDegree).rounded(.down) / stepsPerDegree,
            south: (padded.south * stepsPerDegree).rounded(.down) / stepsPerDegree,
            east: (padded.east * stepsPerDegree).rounded(.up) / stepsPerDegree,
            north: (padded.north * stepsPerDegree).rounded(.up) / stepsPerDegree)
        return snapped.flatMap { covers($0) ? $0 : nil }
    }

    /// The box to ask about when a photo asked for as `kept` does not reach `laps`: both together.
    /// `nil` while it does. Laps may run `toleranceMeters` beyond the laps the photo was for, which
    /// leaves them at least 100 m of photo to every side.
    public static func wider(than kept: GeoBox, for laps: GeoBox, at circuit: Circuit) -> GeoBox? {
        guard let reached = kept.grown(by: toleranceMeters - paddingMeters), !reached.contains(laps),
            let box = box(for: laps, at: circuit)
        else { return nil }
        let both = kept.union(box)
        guard both != kept, both.widthMeters <= maximumSpanMeters * 1.5, both.heightMeters <= maximumSpanMeters * 1.5
        else { return nil }
        return both
    }

    // MARK: - The requests

    /// The size to ask for, in pixels: as many degrees to a pixel both ways, since the service keeps
    /// them so and would otherwise widen the box, `pixelMeters` from north to south, and coarser where
    /// that would be more pixels than it makes.
    public static func pixelSize(of box: GeoBox) -> (width: Int, height: Int) {
        let width = box.east - box.west
        let height = box.north - box.south
        let degrees = max(pixelMeters / GeoBox.metersPerDegreeLatitude, max(width, height) / Double(maximumPixels))
        func pixels(_ side: Double) -> Int { min(max(Int((side / degrees).rounded()), 1), maximumPixels) }
        return (pixels(width), pixels(height))
    }

    /// Asks for the picture of `box`: the answer says where the picture is and what it covers.
    public static func pictureURL(for box: GeoBox) -> URL {
        let size = pixelSize(of: box)
        return request(
            "exportImage",
            [
                ("bbox", text(box)), ("bboxSR", "4326"), ("imageSR", "4326"), ("size", "\(size.width),\(size.height)"),
                ("format", "jpgpng"), ("f", "json"),
            ])
    }

    /// Asks which years' pictures `box` is made of.
    public static func yearURL(for box: GeoBox) -> URL {
        request(
            "query",
            [
                ("geometry", text(box)), ("geometryType", "esriGeometryEnvelope"), ("inSR", "4326"),
                ("spatialRel", "esriSpatialRelIntersects"), ("outFields", "Year,acquisition_date,Category"),
                ("returnGeometry", "false"), ("orderByFields", "Year DESC"), ("f", "json"),
            ])
    }

    private static func request(_ operation: String, _ query: [(String, String)]) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "\(service)/\(operation)"
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // Every part above is a plain host, path and query, so this always makes a URL.
        return components.url ?? URL(filePath: "/")
    }

    private static func text(_ box: GeoBox) -> String {
        [box.west, box.south, box.east, box.north].map { String(format: "%.3f", $0) }.joined(separator: ",")
    }

    private static func page(path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "apps.nationalmap.gov"
        components.path = path
        return components.url
    }

    // MARK: - The answers

    public enum Failure: Error, Equatable {
        /// Not the answer to this question.
        case unreadable
    }

    /// Where the picture is, and what it covers, which can be a little more than was asked for.
    public struct Picture: Equatable, Sendable {
        public var url: URL
        public var width: Int
        public var height: Int
        public var extent: GeoBox
    }

    public static func parsePicture(_ data: Data) throws -> Picture {
        guard let answer = try? JSONDecoder().decode(ExportAnswer.self, from: data),
            answer.width > 0, answer.height > 0, answer.width <= maximumPixels, answer.height <= maximumPixels,
            answer.extent.spatialReference.map({ $0.wkid == 4326 }) ?? true,
            let extent = GeoBox(
                west: answer.extent.xmin, south: answer.extent.ymin, east: answer.extent.xmax, north: answer.extent.ymax
            ),
            // The picture is fetched from where it was asked for, whatever an answer says.
            var link = URLComponents(string: answer.href), link.host == host
        else { throw Failure.unreadable }
        link.scheme = "https"
        guard let url = link.url else { throw Failure.unreadable }
        return Picture(url: url, width: answer.width, height: answer.height, extent: extent)
    }

    /// The newest year a picture was taken in; `nil` when no picture in the answer says. Only the
    /// items of category 1 are pictures: the others are the service's overviews of them.
    public static func parseYear(_ data: Data) throws -> Int? {
        guard let answer = try? JSONDecoder().decode(QueryAnswer.self, from: data) else { throw Failure.unreadable }
        return answer.features.filter { $0.attributes.category == 1 }.compactMap(\.attributes.year)
            .filter { (1_900...2_200).contains($0) }.max()
    }

    /// Whether a picture shows nothing of the place: outside its coverage the service answers with one
    /// that is transparent all over. A twentieth of it showing is a picture, as at a state's border.
    public static func isBlank(opaque: Int, of pixels: Int) -> Bool {
        Double(opaque) < Double(max(pixels, 1)) * 0.05
    }
}

extension GeoBox {
    /// For the constants here, which are known to be good.
    fileprivate init(checkedWest west: Double, south: Double, east: Double, north: Double) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }
}

/// `exportImage`'s answer, as far as it is read.
private struct ExportAnswer: Decodable {
    let href: String
    let width: Int
    let height: Int
    let extent: ExportExtent
}

private struct ExportExtent: Decodable {
    let xmin: Double
    let ymin: Double
    let xmax: Double
    let ymax: Double
    let spatialReference: SpatialReference?
}

private struct SpatialReference: Decodable { let wkid: Int? }

/// `query`'s answer.
private struct QueryAnswer: Decodable { let features: [QueryFeature] }

private struct QueryFeature: Decodable { let attributes: QueryAttributes }

private struct QueryAttributes: Decodable {
    let year: Int?
    let category: Int?

    enum CodingKeys: String, CodingKey {
        case year = "Year"
        case category = "Category"
    }
}
