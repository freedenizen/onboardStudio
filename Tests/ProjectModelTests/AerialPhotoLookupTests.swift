import Foundation
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #918: what is asked about a circuit's aerial photo, and how the answers are read. Invented laps
/// at a public circuit's place; nothing is sent.
@Suite("Aerial photo lookup (#918)")
struct AerialPhotoLookupTests {
    static let circuit = Circuit(id: "Q1", name: "Test Raceway", latitude: 36.585, longitude: -121.754)

    static func fixture(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Fixtures/.aerial/\(name)"))
    }

    static func laps(
        west: Double = -121.7587, south: Double = 36.5813, east: Double = -121.7491, north: Double = 36.5887
    ) throws -> GeoBox {
        try #require(GeoBox(west: west, south: south, east: east, north: north))
    }

    // MARK: - The box

    @Test func theBoxIsPaddedAndMovedOutToAThousandthOfADegree() throws {
        let laps = try Self.laps()
        let box = try #require(AerialPhotoLookup.box(for: laps, at: Self.circuit))
        // 150 m is 0.00136° north and, here, 0.00168° east.
        #expect(box == GeoBox(west: -121.761, south: 36.579, east: -121.747, north: 36.591))
        #expect(laps.grown(by: 150).map(box.contains) == true)
        // Laps a few metres different ask for the same box: it does not say where anybody drove.
        let other = try Self.laps(west: -121.7588, south: 36.5812, east: -121.7490, north: 36.5888)
        #expect(AerialPhotoLookup.box(for: other, at: Self.circuit) == box)
    }

    @Test func nothingIsAskedOutsideCoverage() throws {
        #expect(AerialPhotoSource.covering(Self.circuit) == [.usgs])
        let ontario = Circuit(id: "Q2", name: "Elsewhere", latitude: 44.05, longitude: -78.68, country: "CA")
        let there = try #require(GeoBox(west: -78.69, south: 44.04, east: -78.67, north: 44.06))
        #expect(AerialPhotoSource.covering(ontario).isEmpty && AerialPhotoLookup.box(for: there, at: ontario) == nil)
        // On the line: the circuit inside, its box not.
        let edge = Circuit(id: "Q3", name: "Edge", latitude: 49.575, longitude: -100)
        let across = try #require(GeoBox(west: -100.01, south: 49.57, east: -99.99, north: 49.5795))
        #expect(AerialPhotoLookup.box(for: across, at: edge) == nil)
    }

    /// A session filed under a circuit it was not driven at does not send where it was driven, and nor
    /// does a road trip that began at one.
    @Test func nothingIsAskedForLapsElsewhereOrTooWide() throws {
        let elsewhere = try #require(GeoBox(west: -120.76, south: 36.58, east: -120.75, north: 36.59))
        #expect(AerialPhotoLookup.box(for: elsewhere, at: Self.circuit) == nil)
        let trip = try #require(GeoBox(west: -121.76, south: 36.58, east: -121.5, north: 36.59))
        #expect(AerialPhotoLookup.box(for: trip, at: Self.circuit) == nil)
    }

    @Test func aPhotoIsWidenedOnlyWhenLapsLeaveWhatItWasFor() throws {
        let laps = try Self.laps()
        let kept = try #require(AerialPhotoLookup.box(for: laps, at: Self.circuit))
        #expect(AerialPhotoLookup.wider(than: kept, for: laps, at: Self.circuit) == nil)
        let little = try #require(laps.grown(by: 40))
        #expect(AerialPhotoLookup.wider(than: kept, for: little, at: Self.circuit) == nil)
        // Another configuration, a kilometre further north: both together.
        let longer = try Self.laps(north: 36.5987)
        let both = try #require(AerialPhotoLookup.wider(than: kept, for: longer, at: Self.circuit))
        #expect(both == GeoBox(west: -121.761, south: 36.579, east: -121.747, north: 36.601))
        #expect(AerialPhotoLookup.wider(than: both, for: longer, at: Self.circuit) == nil)
        #expect(AerialPhotoLookup.wider(than: both, for: laps, at: Self.circuit) == nil)
    }

    @Test func theLapsBoundsLeaveOutTheDriveInAndAGPSThatJumps() throws {
        // Ten minutes at 10 Hz: 60 s driving in from the south, then laps of a circle, one fix a mile off.
        let times = (0..<6_000).map { Double($0) / 10 }
        var latitudes = times.map { $0 < 60 ? 36.57 + $0 / 60 * 0.01 : 36.585 + 0.004 * sin($0 / 15) }
        var longitudes = times.map { $0 < 60 ? -121.754 : -121.754 + 0.005 * cos($0 / 15) }
        latitudes[3_000] = 36.7
        longitudes[3_000] = 0
        latitudes[3_001] = .nan
        func channel(_ role: ChannelRole, _ values: [Double]) -> Channel {
            Channel(
                role: role, name: "Position", unit: .degrees, times: times, values: values, interpolation: .linear)
        }
        let channels = [channel(.latitude, latitudes), channel(.longitude, longitudes)]
        let laps = [
            Lap(number: 0, start: 0, end: 60, isComplete: false), Lap(number: 1, start: 60, end: 330, isComplete: true),
            Lap(number: 2, start: 330, end: 599, isComplete: true),
        ]
        let session = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: channels, laps: laps)
        let box = try #require(AerialPhotoLookup.driven(in: session))
        #expect(abs(box.south - 36.581) < 0.000_1 && abs(box.north - 36.589) < 0.000_1)
        #expect(abs(box.west + 121.759) < 0.000_1 && abs(box.east + 121.749) < 0.000_1)
        // With no laps, all of it.
        let unlapped = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: channels, laps: [])
        let all = try #require(AerialPhotoLookup.driven(in: unlapped))
        #expect(all.south < 36.571)
        let empty = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [], laps: laps)
        #expect(AerialPhotoLookup.driven(in: empty) == nil)
    }

    // MARK: - The requests

    @Test func theSizeKeepsPixelsSquareInDegreesAndNeverPassesTheServicesLargest() throws {
        let box = try #require(GeoBox(west: -121.761, south: 36.579, east: -121.747, north: 36.591))
        let size = AerialPhotoLookup.pixelSize(of: box)
        // 0.012° north is 1,326 m, 0.6 m to a pixel.
        #expect(size.height == 2_211 && size.width == 2_579)
        let ratio = (box.east - box.west) / Double(size.width) / ((box.north - box.south) / Double(size.height))
        #expect(abs(ratio - 1) < 0.001)

        let large = try #require(GeoBox(west: -121.8, south: 36.55, east: -121.7, north: 36.6))
        let most = AerialPhotoLookup.pixelSize(of: large)
        #expect(most.width == 4_000 && most.height == 2_000)
    }

    /// The whole of what leaves the Mac: the box, and how the answer should be made.
    @Test func theRequestCarriesTheBoxAndNothingElse() throws {
        let box = try #require(AerialPhotoLookup.box(for: try Self.laps(), at: Self.circuit))
        let picture = AerialPhotoLookup.pictureURL(for: box, from: .usgs)
        #expect(
            picture.absoluteString
                == "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer/exportImage"
                + "?bbox=-121.761,36.579,-121.747,36.591&bboxSR=4326&imageSR=4326&size=2579,2211&format=jpgpng&f=json")
        let year = AerialPhotoLookup.yearURL(for: box, from: .usgs)
        #expect(
            year.absoluteString
                == "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer/query"
                + "?geometry=-121.761,36.579,-121.747,36.591&geometryType=esriGeometryEnvelope&inSR=4326"
                + "&spatialRel=esriSpatialRelIntersects&outFields=Year,acquisition_date,Category"
                + "&returnGeometry=false&orderByFields=Year%20DESC&f=json")
    }

    // MARK: - The answers

    @Test func thePicturesAnswerSaysWhereItIsAndWhatItCovers() throws {
        let picture = try AerialPhotoLookup.parsePicture(try Self.fixture("export-image.json"), from: .usgs)
        #expect(picture.width == 400 && picture.height == 333)
        // A little more than the 0.012° asked for.
        #expect(picture.extent == GeoBox(west: -121.760006, south: 36.58, east: -121.747994, north: 36.59))
        #expect(picture.url.scheme == "https" && picture.url.host() == "imagery.nationalmap.gov")
    }

    @Test(arguments: [
        "", "<html>502</html>", #"{"error":{"code":400,"message":"Invalid"}}"#,
        // A picture somewhere else is not fetched.
        #"{"href":"https://example.com/a.jpg","width":4,"height":3,"extent":{"xmin":0,"ymin":0,"xmax":1,"ymax":1}}"#,
        // Nor one with no size, no area, or in metres.
        #"{"href":"https://imagery.nationalmap.gov/a.jpg","width":0,"height":3,"extent":{"xmin":0,"ymin":0,"xmax":1,"ymax":1}}"#,
        #"{"href":"https://imagery.nationalmap.gov/a.jpg","width":4,"height":3,"extent":{"xmin":1,"ymin":0,"xmax":1,"ymax":1}}"#,
        #"{"href":"https://imagery.nationalmap.gov/a.jpg","width":4,"height":3,"#
            + #""extent":{"xmin":0,"ymin":0,"xmax":1,"ymax":1,"spatialReference":{"wkid":3857}}}"#,
    ])
    func whatIsNotAPictureIsRefused(_ answer: String) {
        #expect(throws: AerialPhotoLookup.Failure.unreadable) {
            try AerialPhotoLookup.parsePicture(Data(answer.utf8), from: .usgs)
        }
    }

    @Test func theYearIsTheNewestPicturesNotAnOverviews() throws {
        #expect(try AerialPhotoLookup.parseYear(try Self.fixture("query-year.json")) == 2022)
        #expect(try AerialPhotoLookup.parseYear(Data(#"{"features":[]}"#.utf8)) == nil)
        #expect(throws: AerialPhotoLookup.Failure.unreadable) {
            try AerialPhotoLookup.parseYear(Data("<html>".utf8))
        }
    }

    @Test func aPictureOfNothingIsBlank() {
        #expect(AerialPhotoLookup.isBlank(shown: 0, of: 40_000))
        #expect(AerialPhotoLookup.isBlank(shown: 1_900, of: 40_000))
        #expect(!AerialPhotoLookup.isBlank(shown: 2_100, of: 40_000), "a place at the edge of the coverage")
        #expect(AerialPhotoLookup.isBlank(shown: 0, of: 0))
    }

    @Test func aBoxThatIsNotOneIsRefused() {
        #expect(GeoBox(west: 1, south: 1, east: 1, north: 2) == nil)
        #expect(GeoBox(west: .nan, south: 1, east: 2, north: 2) == nil)
        #expect(GeoBox(west: 0, south: 0, east: 1, north: 91) == nil)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(GeoBox.self, from: Data(#"{"west":3,"south":0,"east":1,"north":1}"#.utf8))
        }
    }
}
