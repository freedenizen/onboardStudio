import Foundation
import TelemetryKit

// MARK: - Satellite pictures for measuring alone (#942)

extension AerialPhotoSource {
    /// What sets a company's satellite pictures apart from the open photos: the driver has them on an account of their
    /// own, to measure a circuit's edges on and for nothing else. The picture is never kept, and the edges measured on
    /// it are never handed on.
    public struct MeasuringOnly: Equatable, Sendable {
        /// The company's name, which stands in the credit of every edge measured on its pictures: that is how such
        /// edges are known again.
        public let company: String
        /// The terms of the driver's account.
        public let terms: URL
        /// The credits its terms want beside the picture, each a link.
        public let credits: [Credit]
        /// Its own logo, which its terms want on the picture: an image of the app's, in `App/Logos`.
        public var logo: String { company + "Logo" }
        /// Where the logo leads, as on the company's own maps.
        public let home: URL
        /// How many requests the app makes for one picture and no more, lost ones asked for again included.
        public let mostRequests: Int
    }

    /// One credit and where it leads.
    public struct Credit: Equatable, Sendable, Identifiable {
        public let words: String
        public let link: URL
        public var id: String { words }

        /// For the constants below, which the tests hold to being good.
        init(_ words: String, _ link: String) {
            self.words = words
            self.link = URL(string: link) ?? URL(filePath: "/")
        }
    }

    /// The companies whose pictures a circuit's edges may be measured on where no open photo is to be had, in the
    /// order they are asked and Settings lists them. Not among `all`, so whatever fetches a photo to keep, lays one
    /// under Replay or names who has one of a circuit never comes to them.
    public static let measuring: [AerialPhotoSource] = [mapbox, mapTiler]

    // Both companies' descriptions of their tiles and their terms were read on 2026-12-22, and what each answers to no key
    // and to a made-up one was seen. Neither has been asked for a picture: that takes a real key.

    /// Tiles of 512 pixels, so a quarter as many requests as of 256. The key is taken in the address alone.
    static let mapbox = AerialPhotoSource(
        id: "Mapbox Satellite", place: "Mapbox", publisher: "company Mapbox",
        credit: "© Mapbox © OpenStreetMap © Maxar", page: "https://www.mapbox.com/about/maps",
        endpoint: "https://api.mapbox.com/v4/mapbox.satellite",
        tiles: .init(order: .columnFirst, ending: "jpg", zooms: 0...21, sides: [512, 256], mark: "@2x"),
        key: .init(
            place: .query("access_token"), page: "https://console.mapbox.com/account/access-tokens/",
            holder: "your account", check: "0/0/0.jpg", spent: spentWords),
        measuringOnly: .init(
            company: "Mapbox", terms: "https://www.mapbox.com/legal/product-terms", home: "https://www.mapbox.com/",
            credits: [
                .init("© Mapbox", "https://www.mapbox.com/about/maps"),
                .init("© OpenStreetMap", "https://www.openstreetmap.org/copyright"),
                .init("© Maxar", "https://www.maxar.com/"),
                .init("Improve this map", "https://apps.mapbox.com/feedback/"),
            ]))

    /// Its documents say 512 pixels a side in one place and 256 in another. The key is taken in the address alone, and
    /// the description of the tiles, which a check asks for, is not counted. A tile it has not got may be a 204.
    static let mapTiler = AerialPhotoSource(
        id: "MapTiler Satellite", place: "MapTiler", publisher: "company MapTiler",
        credit: "© MapTiler © OpenStreetMap contributors", page: "https://www.maptiler.com/copyright/",
        endpoint: "https://api.maptiler.com/tiles/satellite-v2",
        tiles: .init(order: .columnFirst, ending: "jpg", zooms: 0...21, sides: [512, 256], missing: [404, 204]),
        key: .init(
            place: .query("key"), page: "https://cloud.maptiler.com/account/keys/", holder: "your account",
            check: "tiles.json", checkAnswer: .tileList, spent: spentWords),
        measuringOnly: .init(
            company: "MapTiler", terms: "https://www.maptiler.com/terms/cloud/", home: "https://www.maptiler.com/",
            credits: [
                .init("© MapTiler", "https://www.maptiler.com/copyright/"),
                .init("© OpenStreetMap contributors", "https://www.openstreetmap.org/copyright"),
            ]))

    /// What a 403 says when it is not the key that is wrong but the account that has had its share. Neither company
    /// documents the words; a refused key's have none of these.
    private static let spentWords = ["quota", "exceeded", "suspended"]

    private init(
        id: String, place: String, publisher: String, credit: String, page: String, endpoint: String,
        tiles: AerialPhotoTiles, key: KeyNeed, measuringOnly: MeasuringOnly
    ) {
        self.init(
            id: id, place: place, publisher: publisher, credit: credit, page: page, country: "",
            // As far north and south as Web Mercator goes.
            area: .degrees(-180, -85, 180, 85), endpoint: endpoint, service: .tiles(tiles), maximumPixels: 4_000,
            key: key, measuringOnly: measuringOnly)
    }
}

extension AerialPhotoSource.MeasuringOnly {
    /// Three zooms of the largest box there is take about 250 requests in tiles of 512 pixels and 900 in those of 256.
    fileprivate init(company: String, terms: String, home: String, credits: [AerialPhotoSource.Credit]) {
        self.init(
            company: company, terms: URL(string: terms) ?? URL(filePath: "/"), credits: credits,
            home: URL(string: home) ?? URL(filePath: "/"), mostRequests: 1_000)
    }
}

// MARK: - Whose edges may be handed on

extension AerialPhotoSource {
    /// The companies a credit names.
    static func companies(namedIn credit: String?) -> [String] {
        measuring.compactMap(\.measuringOnly?.company).filter {
            credit?.range(of: $0, options: .caseInsensitive) != nil
        }
    }
}

extension TrackEdges {
    /// The company whose satellite picture the edges were measured on or put right over; `nil` for edges from an open
    /// photo, from laps or by hand.
    public var measuringCompany: String? { AerialPhotoSource.companies(namedIn: source.detail).first }

    /// Whether the edges may leave the driver's own library and projects, in a file for somebody else or with the
    /// app. Mapbox and MapTiler let a driver make them for their own use alone.
    public var mayBeHandedOn: Bool { measuringCompany == nil }
}
