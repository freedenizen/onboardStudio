import CoreGraphics
import CoreVideo
import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import RenderKit

/// The Track Map's road between the circuit's measured edges (#918), on an invented circuit.
@Suite("Track map road (#918)", .gpu)
struct TrackMapRoadTests {
    static let circuit = RoadCircuit()
    static let session = circuit.session
    static let edges = circuit.edges()
    /// What no line, dot or panel here is painted in.
    static let tarmac = RGBAColor(red: 0.1, green: 0.35, blue: 0.75)

    static func renderer(
        _ params: TrackMapParams, session: TelemetrySession = session, edges: TrackEdges? = edges,
        coaching: Bool = false
    ) -> TrackMapRenderer {
        TrackMapRenderer(
            context: ObjectContext(
                objectID: DisplayObjectID(UUID(uuidString: "00000000-0000-0000-0000-000000000918") ?? UUID()),
                frame: .full, opacity: 1, sampler: TelemetrySampler(session: session), sync: .identity,
                cache: RenderCache(), speedUnit: .kph,
                coaching: coaching ? CoachingTrack.make(session: session, reference: .sessionBest) : nil),
            params: params, edges: edges)
    }

    static func params(road: Bool = true, _ change: (inout TrackMapParams) -> Void = { _ in }) -> TrackMapParams {
        var params = TrackMapParams(backgroundColor: RGBAColor(red: 0.35, green: 0.45, blue: 0.3))
        params.showRoad = road
        change(&params)
        return params
    }

    static func frame(_ overlay: any OverlayDrawing, size: Int = 300, at time: Double = 12) throws -> CVPixelBuffer {
        let plan = RenderPlan(
            outputWidth: size, outputHeight: size, frameRate: 30, videoLayers: [], overlays: [overlay])
        return try FrameCompositor(plan: plan).renderFrame(sources: [:], time: time)
    }

    static func image(_ overlay: any OverlayDrawing, size: Int = 300, at time: Double = 12) throws -> CGImage {
        try #require(GoldenImage.image(from: try frame(overlay, size: size, at: time)))
    }

    /// Whether two pictures are the same, byte for byte.
    static func same(_ a: CGImage, _ b: CGImage) -> Bool { GoldenImage.rgba(a) == GoldenImage.rgba(b) }

    static func isTarmac(_ pixel: Pixel) -> Bool { pixel.b > 170 && pixel.r < 60 && pixel.g < 120 }

    // MARK: - Nothing changes unless it is asked for

    @Test func switchedOffTheMapIsTheLineItWas() throws {
        let off = Self.params(road: false)
        let without = try Self.image(Self.renderer(off, edges: nil))
        #expect(Self.same(try Self.image(Self.renderer(off)), without), "the edges alone change nothing")
        try GoldenImage.assertMatches(without, named: "trackmap-road-off")
    }

    @Test func withoutEdgesTheMapIsTheLineItWas() throws {
        let line = try Self.image(Self.renderer(Self.params(road: false)))
        #expect(Self.same(try Self.image(Self.renderer(Self.params(), edges: nil)), line))
        var lapless = Self.session
        lapless.laps = []
        let on = try Self.image(Self.renderer(Self.params(), session: lapless))
        #expect(Self.same(on, try Self.image(Self.renderer(Self.params(road: false), session: lapless))))
    }

    /// A project of the build before, through the planner, against the picture that build drew: the golden
    /// was made long before the road was. Its file says what no file of that build could, and is not believed.
    @Test func aProjectSavedBeforeTheRoadDrawsAsItDid() throws {
        var params = TrackMapParams(backgroundColor: .faceDark)
        params.colorBySector = true
        params.showSectorTicks = true
        params.showRoad = true
        var settings = DataInputSettings()
        let side = SectorMapSession.session
        let places = (0..<200).map { index -> (latitude: Double, longitude: Double) in
            let time = Double(index) * 0.1
            return (side[.latitude]?.value(at: time) ?? 0, side[.longitude]?.value(at: time) ?? 0)
        }
        settings.trackEdges = TrackEdges(
            left: places.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude - 1e-4) },
            right: places.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude + 1e-4) },
            source: .init(kind: .drawn))
        let data = Input(label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
        let project = Project(
            inputs: [data],
            displayObjects: [
                DisplayObject(
                    label: "Map", inputID: data.id, frame: UnitRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9),
                    kind: .trackMap(params))
            ])
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 17
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        let overlay = try #require(
            RenderPlanner.overlays(for: opened, sessions: [data.id: SectorMapSession.session]).first)
        try GoldenImage.assertMatches(try Self.frame(overlay, at: 5), named: "trackmap-sectors")
    }

    /// The planner gives the map its own data input's edges.
    @Test func thePlannerDrawsTheProjectsOwnEdges() throws {
        var settings = DataInputSettings()
        settings.trackEdges = Self.edges
        let data = Input(label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
        let project = Project(
            inputs: [data],
            displayObjects: [
                DisplayObject(label: "Map", inputID: data.id, frame: .full, kind: .trackMap(Self.params()))
            ])
        let overlay = try #require(RenderPlanner.overlays(for: project, sessions: [data.id: Self.session]).first)
        try GoldenImage.assertMatches(try Self.frame(overlay), named: "trackmap-road")
    }

    /// Edges copied while the file was timed in laps are no road for one timed in runs, as its inspector says.
    @Test func aFileTimedInRunsHasNoRoad() throws {
        func image(_ change: (inout DataInputSettings) -> Void) throws -> CGImage {
            var settings = DataInputSettings()
            settings.trackEdges = Self.edges
            settings.lapLine = LapLineSpec(latitude: 46, longitude: 8, headingDegrees: 0)
            change(&settings)
            let data = Input(label: "d", source: MediaReference(path: "x.csv"), kind: .data(settings))
            let map = DisplayObject(label: "Map", inputID: data.id, frame: .full, kind: .trackMap(Self.params()))
            let project = Project(inputs: [data], displayObjects: [map])
            let overlay = try #require(RenderPlanner.overlays(for: project, sessions: [data.id: Self.session]).first)
            return try Self.image(overlay)
        }
        let line = try image { $0.trackEdges = nil }
        let runs = try image {
            $0.runFinishLine = LapLineSpec(latitude: 46.001, longitude: 8, headingDegrees: 0)
        }
        #expect(Self.same(runs, line))
        #expect(!Self.same(try image { _ in }, line), "and in laps it has one")
    }

    // MARK: - The road

    @Test func theRoadBetweenItsEdges() throws {
        try GoldenImage.assertMatches(try Self.frame(Self.renderer(Self.params())), named: "trackmap-road")
    }

    @Test func aStretchWithoutOneSideIsTheLine() throws {
        let edges = Self.circuit.edges(leftMissing: 0.5...0.62)
        try GoldenImage.assertMatches(
            try Self.frame(Self.renderer(Self.params(), edges: edges)), named: "trackmap-road-one-side-unknown")
    }

    /// Measured, so it is road: a viewer can do nothing with a doubt, and the driver is told in the inspector.
    @Test func anUncertainStretchIsRoadLikeTheRest() throws {
        let edges = Self.circuit.edges(doubted: 0.5...0.62)
        let doubted = try Self.image(Self.renderer(Self.params(), edges: edges))
        try GoldenImage.assertMatches(doubted, named: "trackmap-road-uncertain")
        #expect(Self.same(doubted, try Self.image(Self.renderer(Self.params()))))
    }

    /// 1.5 km across in 160 pixels, where 12 m is little more than one.
    @Test func onASmallMapTheRoadIsAsWideAsItsLeast() throws {
        var circuit = Self.circuit
        circuit.across = 1500
        let panel = Self.renderer(Self.params(), session: circuit.session, edges: circuit.edges())
        try GoldenImage.assertMatches(try Self.frame(panel, size: 160), named: "trackmap-road-least-width")
        let road = try #require(Self.road(of: panel, size: 160))
        // Six at 300, with its edges: the scale stops at a half.
        #expect(road.pieces.joined().allSatisfy { abs($0.width + 2 * road.edgeWidth - 160.0 / 300 * 6) < 0.01 })
    }

    @Test func theLeastWidthIsTheDriversToSet() throws {
        let narrow = try #require(Self.road(of: Self.renderer(Self.params { $0.roadLeastWidth = 0 }), size: 300))
        let wide = try #require(Self.road(of: Self.renderer(Self.params { $0.roadLeastWidth = 30 }), size: 300))
        #expect(wide.pieces.joined().allSatisfy { abs($0.width + 2 * wide.edgeWidth - 30) < 0.01 })
        // True to the ground: 20 m along the bottom against 12 m elsewhere.
        let widths = narrow.pieces.joined().map(\.width)
        #expect(abs((widths.max() ?? 0) / (widths.min() ?? 1) - 20.0 / 12) < 0.05)
    }

    static func road(of panel: TrackMapRenderer, size: Double) -> TrackMapRoad? {
        panel.projection.flatMap {
            panel.roadOnMap(
                projection: $0, stretch: nil, bounds: CGRect(x: 0, y: 0, width: size, height: size),
                scale: max(0.5, size / 300))
        }
    }

    /// Across the start, inside the hairpin, everywhere: no hole and no seam in the tarmac.
    @Test func theTarmacHasNoHoles() throws {
        let params = Self.params {
            $0.roadColor = Self.tarmac
            $0.lineColor = Self.tarmac
            $0.dotRadius = 0
            $0.dotColor = Self.tarmac
            $0.roadLeastWidth = 14
        }
        let panel = Self.renderer(params)
        let frame = try Self.frame(panel, at: 1_000)
        for place in try #require(Self.road(of: panel, size: 300)).pieces.joined() {
            for part in [0.25, 0.5, 0.75] {
                let x = Int(place.left.x + (place.right.x - place.left.x) * part)
                let y = Int(place.left.y + (place.right.y - place.left.y) * part)
                #expect(Self.isTarmac(PixelBuffers.pixel(in: frame, x: x, y: y)), "\(x), \(y)")
            }
        }
    }

    /// Through a road that is not quite opaque the video shows, and not the inner half of its edges.
    @Test func aSeeThroughRoadShowsNoEdgesThroughIt() throws {
        let params = Self.params {
            $0.roadColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.4)
            $0.dotRadius = 0
            $0.dotColor = .black
            $0.roadLeastWidth = 14
        }
        let panel = Self.renderer(params)
        let frame = try Self.frame(panel, at: 1_000)
        for place in try #require(Self.road(of: panel, size: 300)).pieces.joined() {
            let pixel = PixelBuffers.pixel(in: frame, x: Int(place.middle.x), y: Int(place.middle.y))
            #expect(pixel.g < 90, "the panel at 60%, and no white")
        }
    }
}

// MARK: - What else a map draws, on the road

extension TrackMapRoadTests {
    @Test func theSectorsColourTheEdges() throws {
        let params = Self.params {
            $0.colorBySector = true
            $0.showSectorTicks = true
            $0.showCornerNumbers = true
        }
        try GoldenImage.assertMatches(try Self.frame(Self.renderer(params)), named: "trackmap-road-sectors")
    }

    @Test func aChannelIsPaintedOnTheTarmac() throws {
        let params = Self.params { $0.colorChannel = "speed" }
        try GoldenImage.assertMatches(try Self.frame(Self.renderer(params)), named: "trackmap-road-channel")
    }

    @Test func coachingIsDrawnOnTheTarmac() throws {
        let params = Self.params {
            $0.showReferenceLine = true
            $0.colorByDelta = true
            $0.showBrakeMarks = true
            $0.showLineSpread = true
        }
        let lap = Self.session.laps[1]
        try GoldenImage.assertMatches(
            try Self.frame(Self.renderer(params, coaching: true), at: lap.start + 10), named: "trackmap-road-coaching")
    }

    /// A map that follows a corner shows that corner's road, at its true width, and none of the rest.
    @Test func aFollowedCornerHasItsOwnRoad() throws {
        let params = Self.params {
            $0.followCorner = true
            $0.showReferenceLine = true
            $0.showCornerNumbers = true
        }
        let panel = Self.renderer(params, coaching: true)
        let track = try #require(panel.context.coaching)
        let lap = Self.session.laps[1]
        let analysis = try #require(track.analyses[lap.number])
        let time = lap.start + analysis.lap.elapsed(atDistance: analysis.corners[0].lap.corner.apexDistance)
        let reading = panel.coachingReading(at: time)
        let projection = try #require(reading.projection)
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 300)
        let road = try #require(
            panel.roadOnMap(projection: projection, stretch: reading.stretch, bounds: bounds, scale: 1))
        #expect(road.pieces.count == 1 && road.lines.isEmpty)
        #expect(road.pieces.joined().allSatisfy { bounds.contains($0.middle) })
        #expect(road.halfWidth > 5, "wider than its least")
        try GoldenImage.assertMatches(try Self.frame(panel, at: time), named: "trackmap-road-corner")
    }

    /// The way to the pits is not between the edges: the line stays, and runs onto the road at both ends.
    @Test func thePitLaneIsStillALine() throws {
        var circuit = Self.circuit
        circuit.pitLane = 40
        let panel = Self.wholeSession(circuit)
        try GoldenImage.assertMatches(try Self.frame(panel), named: "trackmap-road-pit-lane")
        let lines = try #require(Self.road(of: panel, size: 300)).lines
        #expect(lines.count == 1, "\(lines)")
    }

    /// So does one 5 m from the road all the way, behind a wall.
    @Test func thePitLaneBehindAWallIsStillALine() throws {
        var circuit = Self.circuit
        circuit.pitLane = 15
        let lines = try #require(Self.road(of: Self.wholeSession(circuit), size: 300)).lines
        #expect(lines.count == 1 && (lines.first?.count ?? 0) > 60)
    }

    /// Far from any road, a trace is as much a line as beside it.
    @Test func theWayToThePaddockIsStillALine() throws {
        var circuit = Self.circuit
        circuit.paddock = true
        let panel = Self.wholeSession(circuit)
        let projection = try #require(panel.projection)
        #expect(try #require(Self.road(of: panel, size: 300)).lines.last?.upperBound == projection.points.count)
        let frame = try Self.frame(panel, at: 1)
        for metres in [150.0, 250, 450] {
            let place = RoadCircuit.plane.coordinate(at: circuit.point(0, right: -metres))
            let at = projection.point(
                latitude: place.latitude, longitude: place.longitude, in: CGRect(x: 0, y: 0, width: 300, height: 300))
            #expect(PixelBuffers.pixel(in: frame, x: Int(at.x), y: Int(at.y)).r > 200, "\(metres) m away")
        }
    }

    static func wholeSession(_ circuit: RoadCircuit) -> TrackMapRenderer {
        renderer(params { $0.trace = .wholeSession }, session: circuit.session, edges: circuit.edges())
    }

    /// The picture is kept by what it was drawn from, the edges among it.
    @Test func otherEdgesAreAnotherPicture() throws {
        let cache = RenderCache()
        func panel(_ edges: TrackEdges) -> TrackMapRenderer {
            let context = ObjectContext(
                objectID: DisplayObjectID(UUID(uuidString: "00000000-0000-0000-0000-000000000918") ?? UUID()),
                frame: .full, opacity: 1, sampler: TelemetrySampler(session: Self.session), sync: .identity,
                cache: cache)
            return TrackMapRenderer(context: context, params: Self.params(), edges: edges)
        }
        let whole = try Self.image(panel(Self.edges))
        #expect(!Self.same(whole, try Self.image(panel(Self.circuit.edges(leftMissing: 0.5...0.62)))))
        #expect(Self.same(whole, try Self.image(panel(Self.edges))))
    }
}
