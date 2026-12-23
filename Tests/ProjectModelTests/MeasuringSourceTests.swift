import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #942: the companies whose satellite pictures a circuit's edges may be measured on and which are never kept, and
/// the edges, which are the driver's own.
@Suite("Satellite pictures for measuring alone (#942)")
struct MeasuringSourceTests {
    static let mapbox = AerialPhotoSource.mapbox
    static let mapTiler = AerialPhotoSource.mapTiler

    /// Nothing that fetches a photo to keep goes by any list but these.
    @Test func theyAreNoneOfThoseWhosePhotosAreKept() throws {
        #expect(AerialPhotoSource.measuring == [Self.mapbox, Self.mapTiler])
        #expect(AerialPhotoSource.all.allSatisfy { $0.measuringOnly == nil })
        for circuit in CircuitCatalog.all {
            #expect(AerialPhotoSource.covering(circuit).allSatisfy { $0.measuringOnly == nil }, "\(circuit.name)")
        }
        #expect(Set(AerialPhotoSource.measuring.map(\.host)) == ["api.mapbox.com", "api.maptiler.com"])
        for source in AerialPhotoSource.measuring {
            let company = try #require(source.measuringOnly)
            #expect(AerialPhotoSource.named(source.id) == source && source.endpoint.scheme == "https")
            #expect(source.credit.contains(company.company), "its edges are known by it")
            #expect(company.terms.scheme == "https" && company.credits.count >= 2)
            #expect(company.credits.allSatisfy { $0.link.scheme == "https" && $0.link.host() != nil })
            // Every name in the credit kept with the edges is beside the picture too.
            for credit in company.credits where credit.words.hasPrefix("©") {
                #expect(source.credit.contains(credit.words), "\(credit.words)")
            }
            let check = try #require(source.checkURL)
            #expect(source.isOwn(check))
        }
    }

    @Test func aTileIsAskedForAsEachCompanyHasIt() throws {
        let box = try #require(GeoBox(west: -5.475, south: 54.453, east: -5.463, north: 54.459))
        func first(_ source: AerialPhotoSource) throws -> String {
            guard case .tiles(let tiles) = source.service else { return "" }
            let grid = AerialPhotoTileGrid(covering: box, of: tiles)
            #expect(grid.zoom == 16, "0.7 m to a pixel of 512 to a tile")
            let tile = try #require(grid.tiles.first)
            #expect(tile.piece.width == 512 && tile.piece.height == 512)
            return AerialPhotoLookup.tileURL(for: tile, at: grid.zoom, as: tiles, from: source).absoluteString
        }
        // The column from the west and the row from the north, by the formula every web map has.
        #expect(try first(Self.mapbox) == "https://api.mapbox.com/v4/mapbox.satellite/16/31771/20899@2x.jpg")
        #expect(try first(Self.mapTiler) == "https://api.maptiler.com/tiles/satellite-v2/16/31771/20899.jpg")
    }

    /// Boxes of every size a circuit may have, at the three zooms that may be tried: within what the driver is told.
    @Test func theMostRequestsAreMoreThanAnyCircuitTakes() throws {
        var most = [512: 0, 256: 0]
        for side in [512, 256] {
            let tiles = AerialPhotoTiles(order: .columnFirst, ending: "jpg", zooms: 0...21).of(side: side)
            for latitude in [0.0, 25, 48, 52, 65] {
                for metres in stride(from: 1_000.0, through: 15_300, by: 130) {
                    let across = metres / GeoBox.metersPerDegreeLatitude
                    let box = try #require(
                        GeoBox(west: 10.01, south: latitude, east: 10.01 + across, north: latitude + across))
                    var (count, finest) = (0, Int?.none)
                    for _ in 0..<3 {
                        let grid = AerialPhotoTileGrid(covering: box, of: tiles, finest: finest)
                        count += grid.tiles.count
                        finest = grid.zoom - 1
                    }
                    most[side] = max(most[side] ?? 0, count)
                }
            }
        }
        #expect((150...260).contains(most[512] ?? 0) && (600...900).contains(most[256] ?? 0), "\(most)")
        #expect(AerialPhotoSource.measuring.allSatisfy { $0.measuringOnly?.mostRequests == 1_000 })
    }

    /// The user guide says who is asked, at what address, on whose terms and how often at most.
    @Test func theGuideNamesBothAndTheirTerms() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let guide = try String(contentsOf: root.appending(path: "docs/user-guide.md"), encoding: .utf8)
        let lines = guide.components(separatedBy: .newlines)
        let start = try #require(lines.firstIndex(of: "#### Circuits nobody has an open photo of"))
        let section = lines[(start + 1)...].prefix { !$0.hasPrefix("#") }.joined(separator: "\n")
        for source in AerialPhotoSource.measuring {
            let company = try #require(source.measuringOnly)
            for words in [
                "`\(source.host)`", company.terms.absoluteString, source.credit,
                try #require(source.key?.page.absoluteString), "never more than 1,000",
            ] {
                #expect(section.contains(words), "\(words)")
            }
        }
        let tracks = try String(
            contentsOf: root.appending(path: "Sources/ProjectModel/Resources/Tracks/README.md"), encoding: .utf8)
        #expect(tracks.contains("a satellite picture from Mapbox or MapTiler are never accepted"))
    }

    // MARK: - What an answer says of the key

    /// The answers each was seen to give to no key and to a made-up one on 2026-12-22, and one a user of MapTiler's has
    /// written down of an account that had had its share.
    @Test func aSpentAccountIsToldFromARefusedKey() throws {
        let mapbox = try #require(Self.mapbox.key)
        let mapTiler = try #require(Self.mapTiler.key)
        for (need, status, words) in [
            (mapbox, 401, #"{"message":"Not Authorized - Invalid Token"}"#),
            (mapbox, 401, #"{"message": "Not Authorized","error_detail": "Direct access not allowed"}"#),
            (mapbox, 403, #"{"message":"Forbidden"}"#),
            (mapTiler, 403, "Invalid key - Get your FREE key at https://cloud.maptiler.com/account/keys/"),
            (mapTiler, 403, "Missing key - Get your FREE key at https://cloud.maptiler.com/account/keys/"),
            (mapTiler, 403, "Key is missing, invalid or restricted"),
        ] {
            #expect(need.isRefusal(status: status, Data(words.utf8)), "\(words)")
            #expect(!need.isSpent(status: status, Data(words.utf8)), "\(words)")
        }
        let spent = Data("Monthly API request quota exceeded, account temporarily suspended".utf8)
        for need in [mapbox, mapTiler] {
            #expect(need.isSpent(status: 403, spent) && !need.isRefusal(status: 403, spent))
            #expect(need.isSpent(status: 429, Data()) && !need.isRefusal(status: 429, Data()))
            #expect(!need.isSpent(status: 404, Data()) && !need.isSpent(status: 200, spent))
        }
        // The agencies count nothing: a 403 of theirs is about the key, whatever it says.
        let finland = try #require(AerialPhotoSource.finland.key)
        #expect(finland.isRefusal(status: 403, spent) && !finland.isSpent(status: 403, spent))
    }

    // MARK: - Whose the edges are

    static func edges(_ detail: String?, _ kind: TrackEdges.Source.Kind = .aerialPhoto) -> TrackEdges {
        var edges = TrackDefinitionEdgesTests.edges()
        edges.source = .init(kind: kind, detail: detail)
        return edges
    }

    @Test func edgesMeasuredOnTheirPicturesMayNotBeHandedOn() {
        for source in AerialPhotoSource.measuring {
            #expect(!Self.edges(source.credit).mayBeHandedOn && !Self.edges(source.credit, .drawn).mayBeHandedOn)
        }
        #expect(!Self.edges("traced from mapbox").mayBeHandedOn, "written by hand in a file")
        #expect(Self.edges("© MapTiler").measuringCompany == "MapTiler")
        for source in AerialPhotoSource.all { #expect(Self.edges(source.credit).mayBeHandedOn, "\(source.id)") }
        #expect(Self.edges(nil).mayBeHandedOn && Self.edges(nil, .edgeLaps).mayBeHandedOn)
    }

    /// Kept in the driver's library as any are, and left out of a file for somebody else.
    @Test func anExportedDefinitionLeavesThemOut() throws {
        let folders = try TrackLibraryBuiltInTests.Folders()
        let library = folders.library
        try folders.ship(TrackLibraryBuiltInTests.shipped)
        let setup = TrackLibraryBuiltInTests.shipped
        try library.setEdges(Self.edges(Self.mapbox.credit), id: "Q1")
        #expect(library.definition(id: "Q1")?.edges != nil)
        #expect(library.forSharing(setup).edges == nil && library.forSharing(setup).startFinish == setup.startFinish)
        try library.setEdges(Self.edges("USGS NAIP, 2022"), id: "Q1")
        #expect(library.forSharing(setup).edges != nil)
    }

    /// Edges from an open photo that are put right over a satellite picture are its as well from then on.
    @MainActor @Test func edgesPutRightOverThePictureAreItsToo() throws {
        let offsets = TrackEdgeEditorTests.offsets()
        func editor(_ credit: String?, over photo: String) throws -> TrackEdgeEditor {
            let kept = try #require(offsets.edges(source: .init(kind: .aerialPhoto, detail: credit), measured: Date()))
            return TrackEdgeEditor(kept: kept, offsets: offsets, estimate: offsets, photo: photo)
        }
        let open = try editor("USGS NAIP, 2022", over: Self.mapbox.credit)
        #expect(open.result()?.mayBeHandedOn == true, "looking at them changes nothing")
        let undo = UndoManager()
        open.undoManager = undo
        for station in [20, 90] {
            open.drag(.init(side: .left, station: station), to: 9)
            open.endDrag()
        }
        #expect(
            open.result()?.source.detail == "USGS NAIP, 2022; adjusted over © Mapbox © OpenStreetMap © Maxar",
            "once, however often")
        #expect(open.result()?.mayBeHandedOn == false)
        // Another company's picture is named beside the first.
        let both = try editor(Self.mapbox.credit, over: Self.mapTiler.credit)
        both.drag(.init(side: .left, station: 20), to: 9)
        both.endDrag()
        #expect(both.result()?.source.detail?.contains("adjusted over © MapTiler") == true)
        // Over an open photo, as ever.
        let kept = try editor("USGS NAIP, 2022", over: "PNOA CC-BY 4.0 scne.es")
        kept.drag(.init(side: .left, station: 20), to: 9)
        kept.endDrag()
        #expect(kept.result()?.source.detail == "USGS NAIP, 2022")
        // And what is drawn from nothing is its from the start.
        let estimate = TrackEdgeEditorTests.offsets(6, .estimated)
        let drawn = TrackEdgeEditor(kept: nil, offsets: estimate, estimate: estimate, photo: Self.mapTiler.credit)
        drawn.drag(.init(side: .left, station: 20), to: 9)
        drawn.endDrag()
        #expect(drawn.result()?.source.kind == .drawn && drawn.result()?.mayBeHandedOn == false)
    }
}
