import Foundation
import TelemetryKit

/// A publisher of aerial photos the app may ask for a circuit's (#918, #942): where it has them, how it is
/// asked, and the credit its licence wants kept with a photo and with edges measured on it.
///
/// `all` is the open government photos, in order of preference, with those that want the driver's own key last. The
/// two companies whose pictures may not be kept, nor the edges measured on them handed on, are apart, in `measuring`.
public struct AerialPhotoSource: Equatable, Sendable, Identifiable {
    /// How the service is asked. All but the tiles are asked for a box in degrees and answer in them; the app
    /// makes a picture in degrees of the tiles.
    public enum Service: Equatable, Sendable {
        /// ArcGIS `exportImage`, which answers with where the picture is.
        case imageServer
        /// WMS `GetMap`, which answers with the picture.
        case webMap(version: WebMapVersion, layer: String)
        /// ArcGIS `export` of a map, which can answer with the picture.
        case mapServer
        /// Tiles in Web Mercator.
        case tiles(AerialPhotoTiles)
    }

    /// The two ways of asking a WMS for a box as west, south, east, north. (1.3.0 with `EPSG:4326` turns
    /// the axes round, so it is not one of them.)
    public enum WebMapVersion: Equatable, Sendable {
        /// 1.1.1 with `SRS=EPSG:4326`.
        case v111
        /// 1.3.0 with `CRS=CRS:84`.
        case v130
    }

    /// What a photo's record says it came from, so never changed once a build has shipped with it. An
    /// earlier build shows it as the credit, so it is words a person can read.
    public let id: String
    /// The country or the part of one, for a list: "Germany, Bavaria".
    public let place: String
    /// Who is asked, to follow "the" in a sentence: "US Geological Survey".
    public let publisher: String
    /// The credit the licence asks for. ` ({year})` in it is the year the photo was fetched. What is in
    /// square brackets has the day it was, `{date}`, and is for a photo's own credit alone.
    let creditLine: String
    /// Shown for one photo in place of the credit, where the licence asks for no form of words.
    let photoCredit: String?
    /// The page the credit links to.
    public let creditURL: URL
    /// Where it has photos: circuits of these countries (`Circuit.country`), inside this box.
    var countries: Set<String>
    let area: GeoBox
    let endpoint: URLComponents
    public let service: Service
    /// The largest picture it gives for one request, in pixels a side.
    let maximumPixels: Int
    /// The key of the driver's own it wants; `nil` for most, which anybody may ask.
    public let key: KeyNeed?
    /// Set for a company's satellite pictures, which are for measuring alone; `nil` for every open photo.
    public let measuringOnly: MeasuringOnly?

    /// What the source gives, to follow "a key for": "aerial photos of Denmark".
    public var pictures: String {
        measuringOnly == nil ? "aerial photos of \(place)" : "\(place)'s satellite pictures"
    }

    /// The computer asked, and the only one a picture is fetched from.
    var host: String { endpoint.host ?? "" }

    /// The credit with no photo in mind, as in Settings.
    public var credit: String {
        creditLine.replacing(Self.yearMark, with: "").replacing(/\[[^\]]*\]/, with: "")
    }

    /// The credit of a photo from here that shows the ground as it was in `year`, when that is known, and was
    /// fetched at `date`.
    public func credit(year: Int?, fetched date: Date) -> String {
        if let photoCredit { return photoCredit + (year.map { ", \($0)" } ?? "") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        let (dayOfMonth, month, year) = (day.day ?? 1, day.month ?? 1, day.year ?? 0)
        return creditLine.replacing(Self.yearMark, with: " (\(year))")
            .replacing(Self.dateMark, with: String(format: "%02d.%02d.%04d", dayOfMonth, month, year))
            .replacing(/[\[\]]/, with: "")
    }

    private static let yearMark = " ({year})"
    private static let dateMark = "{date}"

    // MARK: - Which one

    /// The one a record names; `nil` for one only a later build knows.
    public static func named(_ id: String) -> AerialPhotoSource? { (all + measuring).first { $0.id == id } }

    /// The sources that may have a photo of `circuit`, in the order to ask them. Several German states' boxes
    /// can hold the same place: of these the one it is deepest inside comes first.
    public static func covering(_ circuit: Circuit) -> [AerialPhotoSource] {
        covering(circuit, in: all)
    }

    static func covering(_ circuit: Circuit, in sources: [AerialPhotoSource]) -> [AerialPhotoSource] {
        sources.filter { $0.covers(circuit) }.map { source in
            // Those of one country are one rank, that of the first of them.
            let rank = sources.firstIndex { $0.countries == source.countries } ?? 0
            return (rank: rank, eccentricity: source.eccentricity(of: circuit), source: source)
        }
        .sorted { ($0.rank, $0.eccentricity) < ($1.rank, $1.eccentricity) }
        .map(\.source)
    }

    /// A circuit whose country is not known goes by the box alone for the USGS, as it did when that was the
    /// only source, and is asked of nobody else: it could be the next country's.
    func covers(_ circuit: Circuit) -> Bool {
        countries.contains(circuit.country.isEmpty ? "US" : circuit.country) && circuit.longitude > area.west
            && circuit.longitude < area.east && circuit.latitude > area.south && circuit.latitude < area.north
    }

    /// 0 in the middle of the box and 1 at its side.
    private func eccentricity(of circuit: Circuit) -> Double {
        let centre = area.centre
        return max(
            abs(circuit.longitude - centre.longitude) / (area.east - area.west),
            abs(circuit.latitude - centre.latitude) / (area.north - area.south)) * 2
    }

    // MARK: - In words

    /// "the mapping agency of Hesse (HVBG) or the mapping agency of Bavaria (LDBV)": who would be asked.
    public static func asked(_ sources: [AerialPhotoSource], joined: ListFormatStyle<StringStyle, [String]>.ListType)
        -> String
    {
        sources.map { "the \($0.publisher)" }
            .formatted(.list(type: joined, width: .standard).locale(Locale(identifier: "en_US")))
    }

    /// Why there is no photo to ask for at `circuit`; `nil` when there may be one.
    public static func absence(at circuit: Circuit) -> String? {
        guard covering(circuit).isEmpty else { return nil }
        guard !circuit.country.isEmpty, !all.contains(where: { $0.countries.contains(circuit.country) }) else {
            return "No open aerial photo of this circuit"
        }
        let name = Locale(identifier: "en_US").localizedString(forRegionCode: circuit.country) ?? circuit.country
        return "No open aerial photos for this country (\(name))"
    }
}
