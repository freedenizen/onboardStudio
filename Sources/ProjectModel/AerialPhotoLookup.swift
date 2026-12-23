import Foundation
import TelemetryKit

/// A circuit's aerial photo (#918): what to ask an `AerialPhotoSource` for, how to read the answers, and
/// when a photo already kept no longer reaches the laps.
///
/// Only a box round the circuit is sent. It is the space the laps took, 150 m wider on every side and
/// moved out to a thousandth of a degree (about 100 m), so it does not say where anybody drove. The
/// network request is the app's; this is the arithmetic.
public enum AerialPhotoLookup {
    /// How far beyond the laps the photo reaches: the runoff, the paddock, and room to fade out in.
    public static let paddingMeters = 150.0
    /// The box is moved out to a multiple of this many degrees.
    static let stepsPerDegree = 1_000.0
    /// How far beyond the laps a photo was fetched for later ones may run before it is fetched again.
    public static let toleranceMeters = 50.0
    /// Metres on the ground a pixel covers from north to south, near the pictures' own.
    public static let pixelMeters = 0.6
    /// The largest picture kept, in pixels a side. One of a source that gives less at once is put together
    /// from pieces.
    public static let maximumPixels = 4_000
    /// Laps that take more room than this are a road, or a GPS that lost its place: nothing is asked.
    public static let maximumSpanMeters = 15_000.0
    /// How far from its circuit's place a box may be: what `CircuitCatalog` recognises a circuit within.
    static let maximumDistanceMeters = 10_000.0
    /// A place with no photo is asked about again after this long.
    public static let askAgainAfter: TimeInterval = 30 * 86_400
    /// How long after a source did not answer it is tried again for more of a place there is a photo of a part of.
    public static let tryAgainAfter: TimeInterval = 86_400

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
    /// asked, because the laps are not at that circuit, take too much room, or are where no source has photos.
    public static func box(for laps: GeoBox, at circuit: Circuit) -> GeoBox? {
        box(for: laps, at: circuit, from: AerialPhotoSource.covering(circuit))
    }

    /// The same, of these `sources`.
    public static func box(for laps: GeoBox, at circuit: Circuit, from sources: [AerialPhotoSource]) -> GeoBox? {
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
        return snapped.flatMap { box in sources.contains { $0.area.contains(box) } ? box : nil }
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

    /// The picture's size in pixels: as many degrees to a pixel both ways, since an image server keeps
    /// them so and would otherwise widen the box, `pixelMeters` from north to south, and coarser where
    /// that would be more pixels than `maximumPixels`.
    public static func pixelSize(of box: GeoBox) -> (width: Int, height: Int) {
        let width = box.east - box.west
        let height = box.north - box.south
        let degrees = max(pixelMeters / GeoBox.metersPerDegreeLatitude, max(width, height) / Double(maximumPixels))
        func pixels(_ side: Double) -> Int { min(max(Int((side / degrees).rounded()), 1), maximumPixels) }
        return (pixels(width), pixels(height))
    }

    /// Part of a picture, asked for by itself.
    public struct Piece: Equatable, Sendable {
        public var box: GeoBox
        /// Where it goes in the whole, in pixels from the left and from the top.
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int
    }

    /// The picture of `box` in pieces `source` will give, row after row from the north-west. Each piece's box
    /// ends where its pixels do, so that together they cover `box` and every pixel is where it would be in
    /// one picture of it.
    public static func pieces(of box: GeoBox, from source: AerialPhotoSource) -> [Piece] {
        let size = pixelSize(of: box)
        /// Where the pieces along a side of `pixels` begin, and the end of the last.
        func cuts(_ pixels: Int) -> [Int] {
            let count = (pixels + source.maximumPixels - 1) / source.maximumPixels
            return (0...count).map { $0 * pixels / count }
        }
        let (columns, rows) = (cuts(size.width), cuts(size.height))
        func longitude(_ x: Int) -> Double {
            x == size.width ? box.east : box.west + (box.east - box.west) * Double(x) / Double(size.width)
        }
        func latitude(_ y: Int) -> Double {
            y == size.height ? box.south : box.north - (box.north - box.south) * Double(y) / Double(size.height)
        }
        return zip(rows, rows.dropFirst()).flatMap { top, bottom in
            zip(columns, columns.dropFirst()).compactMap { left, right in
                GeoBox(west: longitude(left), south: latitude(bottom), east: longitude(right), north: latitude(top))
                    .map { Piece(box: $0, x: left, y: top, width: right - left, height: bottom - top) }
            }
        }
    }

    /// Asks an image server for the picture of `box`: the answer says where the picture is and what it covers.
    public static func pictureURL(for box: GeoBox, from source: AerialPhotoSource) -> URL {
        let size = pixelSize(of: box)
        return request(
            source, "exportImage",
            [
                ("bbox", text(box)), ("bboxSR", "4326"), ("imageSR", "4326"), ("size", "\(size.width),\(size.height)"),
                ("format", "jpgpng"), ("f", "json"),
            ])
    }

    /// Asks an image server which years' pictures `box` is made of.
    public static func yearURL(for box: GeoBox, from source: AerialPhotoSource) -> URL {
        request(
            source, "query",
            [
                ("geometry", text(box)), ("geometryType", "esriGeometryEnvelope"), ("inSR", "4326"),
                ("spatialRel", "esriSpatialRelIntersects"), ("outFields", "Year,acquisition_date,Category"),
                ("returnGeometry", "false"), ("orderByFields", "Year DESC"), ("f", "json"),
            ])
    }

    /// Asks a WMS for one piece: the answer is the picture itself. JPEG, as a PNG of this size is some 30 MB;
    /// what the service has no photo of is white in it.
    public static func mapURL(
        for piece: Piece, version: AerialPhotoSource.WebMapVersion, layer: String, from source: AerialPhotoSource
    ) -> URL {
        request(
            source, nil,
            [
                ("SERVICE", "WMS"), ("VERSION", version == .v111 ? "1.1.1" : "1.3.0"), ("REQUEST", "GetMap"),
                ("LAYERS", layer), ("STYLES", ""),
                version == .v111 ? ("SRS", "EPSG:4326") : ("CRS", "CRS:84"),
                ("BBOX", exactly(piece.box)),
                ("WIDTH", "\(piece.width)"), ("HEIGHT", "\(piece.height)"), ("FORMAT", "image/jpeg"),
            ])
    }

    /// Asks an ArcGIS map for one piece: the answer is the picture itself, JPEG as from a WMS. The service
    /// widens a box whose pixels are not as many degrees both ways, which for these is by less than half a pixel.
    public static func exportURL(for piece: Piece, from source: AerialPhotoSource) -> URL {
        request(
            source, "export",
            [
                ("bbox", exactly(piece.box)), ("bboxSR", "4326"), ("imageSR", "4326"),
                ("size", "\(piece.width),\(piece.height)"), ("format", "jpg"), ("f", "image"),
            ])
    }

    /// The address of one tile. The box itself is not in it.
    public static func tileURL(
        for tile: AerialPhotoTileGrid.Tile, at zoom: Int, as tiles: AerialPhotoTiles, from source: AerialPhotoSource
    ) -> URL {
        let which =
            switch tiles.order {
            case .columnFirst: "\(tile.column)/\(tile.row)"
            case .rowFirst: "\(tile.row)/\(tile.column)"
            }
        var components = source.endpoint
        components.path += "/\(zoom)/\(which)\(tiles.mark).\(tiles.ending)"
        return components.url ?? URL(filePath: "/")
    }

    private static func request(
        _ source: AerialPhotoSource, _ operation: String?, _ query: [(String, String)]
    ) -> URL {
        var components = source.endpoint
        if let operation { components.path += "/\(operation)" }
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // Every part above is a plain host, path and query, so this always makes a URL.
        return components.url ?? URL(filePath: "/")
    }

    /// To a millimetre of latitude, so that pieces meet.
    private static func exactly(_ box: GeoBox) -> String {
        [box.west, box.south, box.east, box.north].map { String(format: "%.8f", $0) }.joined(separator: ",")
    }

    private static func text(_ box: GeoBox) -> String {
        [box.west, box.south, box.east, box.north].map { String(format: "%.3f", $0) }.joined(separator: ",")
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

    public static func parsePicture(_ data: Data, from source: AerialPhotoSource) throws -> Picture {
        guard let answer = try? JSONDecoder().decode(ExportAnswer.self, from: data),
            answer.width > 0, answer.height > 0, answer.width <= maximumPixels, answer.height <= maximumPixels,
            answer.extent.spatialReference.map({ $0.wkid == 4326 }) ?? true,
            let extent = GeoBox(
                west: answer.extent.xmin, south: answer.extent.ymin, east: answer.extent.xmax, north: answer.extent.ymax
            ),
            // The picture is fetched from where it was asked for, whatever an answer says.
            var link = URLComponents(string: answer.href), link.host == source.host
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

    /// Whether a picture shows nothing of the place: outside its coverage a service answers with one that
    /// is transparent, or white, all over. A twentieth of it showing is a picture, as at a state's border.
    public static func isBlank(shown: Int, of pixels: Int) -> Bool {
        share(shown, of: pixels) < 0.05
    }

    /// Whether so little of the place is in a picture that it is another's to have: at a border a country's or
    /// a state's service gives its own side, and white for the rest.
    public static func isMostlyMissing(shown: Int, of pixels: Int) -> Bool {
        share(shown, of: pixels) < 0.5
    }

    /// Whether a picture shows as good as all of the place, so that no other source need be asked. A few
    /// roofs and lines are as white as a picture of nothing.
    public static func isWhole(shown: Int, of pixels: Int) -> Bool {
        share(shown, of: pixels) >= 0.95
    }

    private static func share(_ shown: Int, of pixels: Int) -> Double { Double(shown) / Double(max(pixels, 1)) }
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
