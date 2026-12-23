import Foundation

extension AerialPhotoSource {
    /// Where in a request the publisher takes the key: in a header wherever it does, as an address is what
    /// logs and messages show.
    public enum KeyPlace: Equatable, Sendable {
        case header(String)
        /// HTTP's Basic authentication, the key as the user and no password.
        case userName
        /// A parameter of the address, for a publisher that takes it nowhere else.
        case query(String)
    }

    /// What a check of a key asks for: a tile, or the description of a service's tiles (TileJSON).
    public enum CheckAnswer: Sendable { case tile, tileList }

    /// What a publisher that gives its photos to those with a key of their own wants (#942): where in a request
    /// the key goes, where one is got, and how it says no. The key itself is never here.
    public struct KeyNeed: Equatable, Sendable {
        public let place: KeyPlace
        /// The publisher's own page where a key is got.
        public let page: URL
        /// What the publisher can tie a request to by its key, to follow "tie them to".
        public let holder: String
        /// The small thing asked for to see whether a key works, under the source's address. No circuit is in it.
        let check: String
        /// What a key that works is answered with there.
        public let checkAnswer: CheckAnswer
        /// The words of a refusal that comes as a 400, for a publisher that says it so.
        let refusal: String?
        /// The words of an answer that is not about the key but about its account, which has had all the requests it
        /// may make for now; none for a publisher that does not count them.
        let spent: [String]

        /// Whether an answer is that the key's account has no requests left for now. It comes with a status that is
        /// otherwise a refusal of the key, so it is asked first.
        public func isSpent(status: Int, _ body: Data) -> Bool {
            guard !spent.isEmpty else { return false }
            if status == 429 || status == 402 { return true }
            let words = String(bytes: body.prefix(2_000), encoding: .isoLatin1)?.lowercased() ?? ""
            return status == 403 && spent.contains(where: words.contains)
        }

        /// Whether an answer is the publisher refusing the key.
        public func isRefusal(status: Int, _ body: Data) -> Bool {
            if isSpent(status: status, body) { return false }
            return switch status {
            case 401, 403: true
            case 400: refusal.map { body.prefix(2_000).range(of: Data($0.utf8)) != nil } ?? false
            default: false
            }
        }
    }

    /// What is asked for to see whether a key works; `nil` for a source that wants none.
    public var checkURL: URL? {
        guard let key else { return nil }
        var components = endpoint
        components.path += "/" + key.check
        return components.url
    }

    /// Whether `url` is the source's own computer, the only one its key may go to.
    public func isOwn(_ url: URL) -> Bool {
        url.scheme == "https" && !host.isEmpty && url.host() == host && url.port == endpoint.port
    }

    /// Those that want a key, in the order Settings lists them.
    public static let keyed: [AerialPhotoSource] = all.filter { $0.key != nil } + measuring
}

// MARK: - The sources (#942)

// Each publisher's description of its service, its licence and its page on keys were read on 2026-12-22, and what
// each answers to no key and to a made-up one was seen. None has been asked for a picture: that takes a real key.

extension AerialPhotoSource {
    /// Denmark's spring orthophotos, the newest, as Web Mercator tiles. CC BY 4.0, GeoDanmark to be credited. From
    /// Datafordeleren and not the same agency's Dataforsyningen, whose `orto_foraar` is the photos of 2004 to 2011
    /// and where a person's own key lasts 14 days since 30 November 2026; here it is two years. Its guide has the
    /// key in the address alone, and one in a header is as none.
    static let denmark = AerialPhotoSource(
        id: "GeoDanmark Ortofoto", place: "Denmark", publisher: "Danish data service Datafordeleren",
        credit: "GeoDanmark-ortofoto, GeoDanmark and Klimadatastyrelsen, CC BY 4.0",
        page: "https://datafordeler.dk/dataoversigt/geodanmark-ortofoto/ortofoto-foraar-wmts/", country: "DK",
        area: .degrees(8, 54.5, 15.3, 57.8),
        endpoint: "https://wmts.datafordeler.dk/GeoDanmarkOrto/orto_foraar_webm/1.0.0/WMTS/orto_foraar_webm/default/"
            + "DFD_GoogleMapsCompatible",
        service: .tiles(.init(order: .rowFirst, ending: "jpg", zooms: 0...20)), maximumPixels: 4_000,
        key: .init(
            place: .query("apikey"), page: "https://portal.datafordeler.dk/", holder: "your account",
            check: "7/40/67.jpg"))

    /// CC BY 4.0: the National Land Survey, the dataset and the time it was got. The free service goes no further in
    /// than zoom 16, whose pixels are about 1.2 m in Finland; finer ones are for those with a contract.
    static let finland = AerialPhotoSource(
        id: "MML Orthophoto", place: "Finland", publisher: "National Land Survey of Finland",
        credit: "Contains data from the National Land Survey of Finland Orthophoto[ {date}], CC BY 4.0",
        page: "https://www.maanmittauslaitos.fi/en/opendata-licence-cc40", country: "FI",
        area: .degrees(19, 59.5, 31.7, 70.2),
        endpoint: "https://avoin-karttakuva.maanmittauslaitos.fi/avoin/wmts/1.0.0/ortokuva/default/"
            + "WGS84_Pseudo-Mercator",
        service: .tiles(.init(order: .rowFirst, ending: "jpg", zooms: 0...16)), maximumPixels: 4_000,
        key: .init(
            place: .userName, page: "https://www.maanmittauslaitos.fi/rajapinnat/api-avaimen-ohje",
            holder: "your account", check: "5/9/18.jpg"))

    /// The two main islands and Stewart Island. CC BY 4.0, in the words its page on attribution gives. WebP, as LINZ's
    /// own examples have it: it is clear where there is no photo, where a JPEG would be black. Its guide has the key in the
    /// address, and its own code, which is public, takes it in this header too. A key can be had with no account.
    static let newZealand = AerialPhotoSource(
        id: "LINZ Basemaps", place: "New Zealand", publisher: "New Zealand agency Toitū Te Whenua (LINZ)",
        credit: "© LINZ CC BY 4.0 © Imagery Basemap contributors",
        page: "https://www.linz.govt.nz/products-services/data/licensing-and-using-data/"
            + "attributing-linz-basemaps-data",
        country: "NZ", area: .degrees(166.3, -47.4, 178.7, -34.3),
        endpoint: "https://basemaps.linz.govt.nz/v1/tiles/aerial/3857",
        service: .tiles(.init(order: .columnFirst, ending: "webp", zooms: 0...22)), maximumPixels: 4_000,
        key: .init(
            place: .header("X-LINZ-Api-Key"), page: "https://basemaps.linz.govt.nz/",
            holder: "one another, and to you if the key is in your name",
            check: "tile.json", checkAnswer: .tileList, refusal: "API Key"))
}

extension AerialPhotoSource.KeyNeed {
    /// For the constants above, which the tests hold to being good.
    init(
        place: AerialPhotoSource.KeyPlace, page: String, holder: String, check: String,
        checkAnswer: AerialPhotoSource.CheckAnswer = .tile, refusal: String? = nil, spent: [String] = []
    ) {
        self.place = place
        self.page = URL(string: page) ?? URL(filePath: "/")
        self.holder = holder
        self.check = check
        self.checkAnswer = checkAnswer
        self.refusal = refusal
        self.spent = spent
    }
}
