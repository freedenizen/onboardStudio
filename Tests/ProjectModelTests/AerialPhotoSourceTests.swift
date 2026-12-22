import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #942: whose aerial photos a circuit can have, what each is asked, and the credit that goes with one.
/// Nothing is sent.
@Suite("Aerial photo sources by country (#942)")
struct AerialPhotoSourceTests {
    static func ids(_ latitude: Double, _ longitude: Double, _ country: String) -> [String] {
        AerialPhotoSource.covering(
            Circuit(id: "Q1", name: "Test", latitude: latitude, longitude: longitude, country: country)
        ).map(\.id)
    }

    // MARK: - The list

    @Test func everySourceCanBeAskedAndNamed() throws {
        let all = AerialPhotoSource.all
        #expect(Set(all.map(\.id)).count == all.count && all.first == .usgs)
        for source in all {
            #expect(source.endpoint.scheme == "https" && !source.host.isEmpty, "\(source.id)")
            #expect(source.endpoint.queryItems == nil && source.creditURL.scheme == "https", "\(source.id)")
            let area = source.area
            #expect(
                GeoBox(west: area.west, south: area.south, east: area.east, north: area.north) == area, "\(source.id)")
            #expect((1_000...4_000).contains(source.maximumPixels), "\(source.id)")
            #expect(!source.credit.isEmpty && !source.credit.contains("{"), "\(source.id)")
            #expect(AerialPhotoSource.named(source.id) == source)
        }
        #expect(AerialPhotoSource.named("Some later one") == nil)
    }

    /// Their terms forbid measuring on their pictures.
    @Test func noneIsAMapWhoseTermsForbidIt() {
        for source in AerialPhotoSource.all {
            for name in ["apple", "google", "bing", "virtualearth", "arcgisonline", "esri", "here.com", "mapbox"] {
                #expect(!source.host.contains(name), "\(source.id)")
            }
        }
    }

    // MARK: - Which one

    @Test func aCircuitGoesByItsCountryAndTheBox() {
        #expect(Self.ids(36.585, -121.754, "US") == ["USGS NAIP"])
        #expect(Self.ids(52.388, 4.543, "NL") == ["Luchtfoto Beeldmateriaal"])
        #expect(Self.ids(41.57, 2.261, "ES") == ["PNOA"] && Self.ids(47.954, 0.211, "FR") == ["BD ORTHO"])
        #expect(Self.ids(37.229, -8.631, "PT") == ["Ortos 2018"] && Self.ids(47.066, 7.288, "CH") == ["SWISSIMAGE"])
        // Belgium has a source for each half, both asked where their boxes overlap.
        #expect(Self.ids(50.989, 5.256, "BE") == ["Luchtopnamen Digitaal Vlaanderen"])
        #expect(Self.ids(50.437, 5.971, "BE") == ["SPW Orthophotos"])
        #expect(Set(Self.ids(50.7, 4.4, "BE")) == ["Luchtopnamen Digitaal Vlaanderen", "SPW Orthophotos"])
        #expect(Self.ids(47.22, 14.765, "AT") == ["basemap.at Orthofoto"])
        #expect(
            Self.ids(49.205, 16.445, "CZ") == ["ČÚZK Ortofoto"] && Self.ids(46.446, 15.811, "SI") == ["GURS DOF025"])
        #expect(Self.ids(58.41, 24.45, "EE") == ["Estonian Orthophoto"])
        #expect(Self.ids(34.842, 136.539, "JP") == ["GSI seamlessphoto"])
        // One province of Canada, and of Japan not the atoll whose picture wants another credit.
        #expect(Self.ids(47.039, -65.529, "CA") == ["GeoNB Imagery"])
        #expect(Self.ids(20.42, 136.08, "JP").isEmpty)
        // In the box of the 48 states, and not in the country.
        #expect(Self.ids(44.05, -78.68, "CA").isEmpty)
        // In the country, and not in the box: Hawaii, an overseas department, the Azores.
        #expect(Self.ids(21.3, -158.1, "US").isEmpty && Self.ids(-21, 55.5, "FR").isEmpty)
        #expect(Self.ids(37.75, -25.6, "PT").isEmpty)
        // No country known: the USGS by the box alone.
        #expect(Self.ids(36.585, -121.754, "") == ["USGS NAIP"])
    }

    /// #942: a circuit of no known country in the box of a German state could be Poland's.
    @Test func aCircuitOfNoKnownCountryIsAskedOfNobodyButTheUSGS() {
        #expect(Self.ids(53.42, 14.77, "").isEmpty && Self.ids(45.45, 10.33, "").isEmpty)
        for circuit in CircuitCatalog.all {
            for source in AerialPhotoSource.covering(circuit) where source != .usgs {
                #expect(source.countries.contains(circuit.country), "\(circuit.id) of \(source.id)")
            }
        }
        for (id, country) in [("Q97373192", "PL"), ("Q111103709", "IT"), ("Q141164572", "US")] {
            #expect(CircuitCatalog.circuit(id: id)?.country == country)
        }
    }

    /// The user guide says who is asked, and at what address: these and nobody else.
    @Test func theGuideNamesEveryHostAndNoOther() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/user-guide.md")
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
        let start = try #require(lines.firstIndex(of: "#### Where the photos come from"))
        let section = lines[(start + 1)...].prefix { !$0.hasPrefix("#") }
        // Circuits in | who is asked | `address` | licence and credit
        let rows = section.filter { $0.hasPrefix("|") }.dropFirst(2)
        let named = rows.map { row in
            row.split(separator: "|").dropFirst(2).first.map {
                $0.trimmingCharacters(in: CharacterSet(charactersIn: " `"))
            }
        }
        #expect(rows.count == AerialPhotoSource.all.count)
        #expect(Set(named) == Set(AerialPhotoSource.all.map(\.host)))
    }

    @Test func aGermanCircuitIsAskedOfTheStatesItMayBeInAndTheLikeliestFirst() {
        // Hockenheim: in the boxes of three states, and in the middle of none but its own.
        let hockenheim = Self.ids(49.328, 8.566, "DE")
        #expect(Set(hockenheim) == ["LGL-BW DOP20", "LVermGeoRP DOP20"] && hockenheim.count == 2)
        let norisring = Self.ids(49.431, 11.125, "DE")
        #expect(norisring == ["Bayern DOP20"])
        #expect(Self.ids(50.336, 6.948, "DE").contains("LVermGeoRP DOP20"))
        // Saarland is all inside its neighbour's box: both are asked.
        #expect(Set(Self.ids(49.469, 7.141, "DE")) == ["LVGL-SL DOP20", "LVermGeoRP DOP20"])
        #expect(Self.ids(52.48, 13.39, "DE").contains("BB-BE DOP20"))
    }

    @Test func theFirstChoiceComesFirstWhateverTheBoxes() throws {
        // The same place in two sources' boxes, deep inside the second's.
        let first = Self.source(id: "First", country: "NL", area: .degrees(4.5, 52, 10, 58))
        var second = Self.source(id: "Second", area: .degrees(0, 48, 9, 56))
        second.countries = ["NL", "BE"]
        let circuit = Circuit(id: "Q1", name: "Test", latitude: 52.1, longitude: 4.6, country: "NL")
        #expect(AerialPhotoSource.covering(circuit, in: [first, second]).map(\.id) == ["First", "Second"])
        #expect(AerialPhotoSource.covering(circuit, in: [second, first]).map(\.id) == ["Second", "First"])
    }

    @Test func aBoxIsMadeWhereverThereIsASource() throws {
        let laps = try #require(GeoBox(west: 4.536, south: 52.384, east: 4.553, north: 52.392))
        let dutch = Circuit(id: "Q1", name: "Test", latitude: 52.388, longitude: 4.543, country: "NL")
        #expect(
            AerialPhotoLookup.box(for: laps, at: dutch)
                == GeoBox(west: 4.533, south: 52.382, east: 4.556, north: 52.394))
        let elsewhere = Circuit(id: "Q1", name: "Test", latitude: 52.388, longitude: 4.543, country: "GB")
        #expect(AerialPhotoLookup.box(for: laps, at: elsewhere) == nil)
    }

    @Test func aPlaceNobodyHasPhotosOfIsSaidToHaveNone() {
        func absence(_ latitude: Double, _ longitude: Double, _ country: String) -> String? {
            AerialPhotoSource.absence(
                at: Circuit(id: "Q1", name: "Test", latitude: latitude, longitude: longitude, country: country))
        }
        #expect(absence(52.07, -1.02, "GB") == "No open aerial photos for this country (United Kingdom)")
        #expect(absence(44.05, -78.68, "CA") == "No open aerial photo of this circuit")
        #expect(absence(50.437, 5.971, "BE") == nil && absence(34.842, 136.539, "JP") == nil)
        #expect(absence(0, 0, "") == "No open aerial photo of this circuit")
        #expect(absence(36.585, -121.754, "US") == nil && absence(52.388, 4.543, "NL") == nil)
    }

    // MARK: - The requests

    static func source(
        id: String = "Test", country: String = "NL",
        area: GeoBox = .degrees(0, 48, 9, 56), maximumPixels: Int = 150
    ) -> AerialPhotoSource {
        AerialPhotoSource(
            id: id, place: "Test", publisher: "test", credit: "Test", page: "https://example.com/", country: country,
            area: area, endpoint: "https://example.com/wms", service: .webMap(version: .v111, layer: "photo"),
            maximumPixels: maximumPixels)
    }

    static func url(_ source: AerialPhotoSource, _ piece: AerialPhotoLookup.Piece) throws -> String {
        guard case .webMap(let version, let layer) = source.service else { return "" }
        return AerialPhotoLookup.mapURL(for: piece, version: version, layer: layer, from: source).absoluteString
    }

    /// The whole of what leaves the Mac: the box, and how the answer should be made.
    @Test func aMapServiceIsSentTheBoxAsWestSouthEastNorth() throws {
        let spanish = try #require(GeoBox(west: 2.25, south: 41.562, east: 2.272, north: 41.575))
        let one = AerialPhotoLookup.pieces(of: spanish, from: .spain)
        #expect(one.count == 1 && one.first?.box == spanish)
        #expect(
            try Self.url(.spain, try #require(one.first))
                == "https://www.ign.es/wms-inspire/pnoa-ma?SERVICE=WMS&VERSION=1.1.1&REQUEST=GetMap"
                + "&LAYERS=OI.OrthoimageCoverage&STYLES=&SRS=EPSG:4326"
                + "&BBOX=2.25000000,41.56200000,2.27200000,41.57500000&WIDTH=4000&HEIGHT=2364&FORMAT=image/jpeg")
        let french = try #require(GeoBox(west: 0.2, south: 47.95, east: 0.21, north: 47.96))
        #expect(
            try Self.url(.france, try #require(AerialPhotoLookup.pieces(of: french, from: .france).first))
                == "https://data.geopf.fr/wms-r/wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap"
                + "&LAYERS=HR.ORTHOIMAGERY.ORTHOPHOTOS&STYLES=&CRS=CRS:84"
                + "&BBOX=0.20000000,47.95000000,0.21000000,47.96000000&WIDTH=1842&HEIGHT=1842&FORMAT=image/jpeg")
    }

    @Test func aPictureLargerThanAServiceGivesIsAskedForInPieces() throws {
        let box = try #require(GeoBox(west: 4.533, south: 52.382, east: 4.556, north: 52.394))
        let size = AerialPhotoLookup.pixelSize(of: box)
        let pieces = AerialPhotoLookup.pieces(of: box, from: .netherlands)
        #expect(size.width == 4_000 && size.height == 2_087 && pieces.count == 4)
        #expect(pieces.allSatisfy { $0.width <= 2_000 && $0.height <= 2_000 })
        // Every pixel once.
        #expect(pieces.reduce(0) { $0 + $1.width * $1.height } == size.width * size.height)
        #expect(pieces.map { [$0.x, $0.y] } == [[0, 0], [2_000, 0], [0, 1_043], [2_000, 1_043]])
        // They meet, reach exactly the box, and lie where their pixels do.
        #expect(pieces[0].box.east == pieces[1].box.west && pieces[0].box.south == pieces[2].box.north)
        #expect(pieces[0].box.west == box.west && pieces[0].box.north == box.north)
        #expect(pieces[3].box.east == box.east && pieces[3].box.south == box.south)
        for piece in pieces {
            let west = box.west + (box.east - box.west) * Double(piece.x) / Double(size.width)
            let north = box.north - (box.north - box.south) * Double(piece.y) / Double(size.height)
            #expect(abs(piece.box.west - west) < 1e-9 && abs(piece.box.north - north) < 1e-9)
        }
    }

    // MARK: - The credit

    @Test func theCreditIsTheOneTheLicenceAsksFor() throws {
        let fetched = Date(timeIntervalSince1970: 1_781_395_200)  // 2026
        #expect(AerialPhotoSource.usgs.credit == "Aerial photos: USGS, USDA, The National Map")
        #expect(AerialPhotoSource.usgs.creditURL.absoluteString == "https://apps.nationalmap.gov/basemap/")
        #expect(AerialPhotoSource.usgs.credit(year: 2022, fetched: fetched) == "USGS NAIP, 2022")
        #expect(AerialPhotoSource.usgs.credit(year: nil, fetched: fetched) == "USGS NAIP")
        #expect(AerialPhotoSource.spain.credit(year: nil, fetched: fetched) == "PNOA CC-BY 4.0 scne.es")
        // The year the data was got, where a licence wants it, and none in a list.
        let badenWuerttemberg = try #require(AerialPhotoSource.named("LGL-BW DOP20"))
        #expect(
            badenWuerttemberg.credit(year: nil, fetched: fetched) == "LGL-BW (2026), dl-de/by-2-0, www.lgl-bw.de")
        #expect(badenWuerttemberg.credit == "LGL-BW, dl-de/by-2-0, www.lgl-bw.de")
    }

    /// #942, part 2.
    @Test func theCreditsOfTheTilesAndTheLaterServicesAreTheirPublishers() {
        let fetched = Date(timeIntervalSince1970: 1_781_395_200)  // 14 June 2026
        func credit(_ source: AerialPhotoSource) -> String { source.credit(year: nil, fetched: fetched) }
        // The day it was got, where a licence wants the data's date, and none in a list.
        #expect(
            credit(.estonia) == "Orthophoto 14.06.2026, Republic of Estonia Land and Spatial Development Board")
        #expect(
            AerialPhotoSource.estonia.credit == "Orthophoto, Republic of Estonia Land and Spatial Development Board")
        #expect(
            credit(.slovenia)
                == "Geodetska uprava Republike Slovenije, ortofoto, stanje zbirke podatkov 14.06.2026, CC BY 4.0")
        #expect(AerialPhotoSource.slovenia.credit == "Geodetska uprava Republike Slovenije, ortofoto, CC BY 4.0")
        #expect(credit(.austria) == "Data source: basemap.at, CC BY 4.0")
        #expect(AerialPhotoSource.austria.creditURL.absoluteString == "https://basemap.at/")
        #expect(credit(.japan).hasPrefix("地理院タイル（全国最新写真）を加工して作成") && credit(.japan).contains("国土地理院"))
        #expect(AerialPhotoSource.japan.creditURL.absoluteString.hasSuffix("/development/ichiran.html"))
        #expect(
            credit(.wallonia)
                == "Source : Service public de Wallonie (SPW) - Orthophotos - "
                + "Vues aériennes les plus récentes, CC BY 4.0")
        #expect(credit(.czechia).contains("© ČÚZK"))
        #expect(
            credit(.newBrunswick) == "Contains information licensed under the Open Government Licence – New Brunswick")
    }

    @Test func whoIsAskedReadsAsASentence() throws {
        #expect(AerialPhotoSource.asked([.usgs], joined: .or) == "the US Geological Survey")
        let two = try ["Hessen DOP20", "Bayern DOP20"].map { try #require(AerialPhotoSource.named($0)) }
        #expect(
            AerialPhotoSource.asked(two, joined: .or)
                == "the mapping agency of Hesse (HVBG) or the mapping agency of Bavaria (LDBV)")
    }
}
