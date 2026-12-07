import CoreGraphics
import CoreVideo
import Foundation
import Testing

@testable import ProjectModel
@testable import RenderKit
@testable import TelemetryKit

/// #780: objects in a project made since leave out the speed recorded where the GPS was unsound.
/// A short stretch is bridged; a long one shows no reading — a dash, a break in the line, no
/// needle. A project saved before shows every reading, as it did.
@Suite("Speed drawn around unsound GPS (#780)", .gpu)
struct UnsoundSpeedRenderTests {
    typealias Gap = GPSQuality.Gap

    /// The synthetic session with its speed reading 60 m/s, as a receiver without a fix reports
    /// it, from 2 s to 3 s (bridged) and from 5.5 s to 9.5 s (longer than the bridge).
    static let stretches = [Gap(start: 2, end: 3), Gap(start: 5.5, end: 9.5)]

    static func session(shown: Bool) -> TelemetrySession {
        var session = SyntheticSession.session
        let speed = try? #require(session[.speed])
        if let speed {
            let values = zip(speed.times, speed.values).map { time, value in
                stretches.contains { $0.start <= time && time <= $0.end } ? 60 : value
            }
            session.add(
                Channel(role: .speed, name: speed.name, unit: speed.unit, times: speed.times, values: values))
        }
        session.gpsQuality = GPSQuality(rateHertz: 10, precisionMeters: 1, unsoundStretches: stretches)
        if shown { session.leaveOutUnsound(of: [.speed], bridgingUpTo: ShownReading.defaultBridgeSeconds) }
        return session
    }

    func context(shown: Bool) -> ObjectContext {
        ObjectContext(
            objectID: DisplayObjectID(UUID(uuidString: "00000000-0000-0000-0000-000000000780") ?? UUID()),
            frame: UnitRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9), opacity: 1,
            sampler: TelemetrySampler(session: Self.session(shown: shown)), sync: .identity, cache: RenderCache(),
            speedUnit: .kph)
    }

    func render(_ kind: DisplayObjectKind, shown: Bool = true, time: Double) throws -> CVPixelBuffer {
        let renderer = try #require(RenderPlanner.renderer(for: kind, context: context(shown: shown)))
        let plan = RenderPlan(outputWidth: 400, outputHeight: 400, frameRate: 30, videoLayers: [], overlays: [renderer])
        return try FrameCompositor(plan: plan).renderFrame(sources: [:], time: time)
    }

    static let speedometer = DisplayObjectKind.speedometer(.speedometer(unit: .kph, max: 240))

    static var graph: DisplayObjectKind {
        var params = GraphParams(series: [GraphSeries(channel: "speed")], axis: .time, window: 10, label: "SPEED")
        params.playheadPosition = 1
        params.minValue = 0
        params.maxValue = 240
        return .graph(params)
    }

    // MARK: - Goldens (new behaviour)

    @Test func aDialHasNoNeedleAndADashWhereThereIsNoReading() throws {
        try GoldenImage.assertMatches(try render(Self.speedometer, time: 7), named: "speedometer-unsound-long-7s")
    }

    @Test func aDialRunsStraightAcrossAShortStretch() throws {
        try GoldenImage.assertMatches(try render(Self.speedometer, time: 2.5), named: "speedometer-unsound-short-2.5s")
    }

    @Test func aGraphBridgesTheShortStretchAndBreaksAtTheLongOne() throws {
        try GoldenImage.assertMatches(try render(Self.graph, time: 10), named: "graph-unsound-10s")
    }

    // MARK: - What each object reads

    @Test func aSavedProjectsDialStillShowsTheSpike() throws {
        let saved = try render(Self.speedometer, shown: false, time: 7)
        let new = try render(Self.speedometer, time: 7)
        let a = try #require(GoldenImage.image(from: saved))
        let b = try #require(GoldenImage.image(from: new))
        #expect(GoldenImage.difference(a, b, tolerance: 0) != nil, "the spike is drawn in a saved project")
        let gauge = GaugeRenderer(context: context(shown: false), params: .speedometer(unit: .kph, max: 240))
        #expect(gauge.displayValue(of: "speed", at: 7).map { $0.rounded() } == 216)  // 60 m/s
        let shownGauge = GaugeRenderer(context: context(shown: true), params: .speedometer(unit: .kph, max: 240))
        #expect(shownGauge.displayValue(of: "speed", at: 7) == nil)
        #expect(shownGauge.displayValue(of: "speed", at: 4) != nil)
    }

    @Test func aSmoothedDialDoesNotCarryAReadingIntoTheStretch() {
        var params = GaugeParams.speedometer(unit: .kph, max: 240)
        params.needle.smoothingSeconds = 1
        let gauge = GaugeRenderer(context: context(shown: true), params: params)
        #expect(gauge.displayValue(of: "speed", at: 5.8) == nil)
        #expect(gauge.displayValue(of: "speed", at: 5) != nil)
    }

    @Test func theGraphsLineBreaksOnlyAtTheLongStretch() throws {
        guard case .graph(let params) = Self.graph else { return #expect(Bool(false)) }
        let new = GraphRenderer(context: context(shown: true), params: params).layout(at: 10, pointBudget: 101)
        let line = try #require(new.traces.first)
        #expect(line.breaks.count == 1, "one break, at 5.5–9.5; 2–3 is bridged")
        #expect(!line.noReadingNow)
        #expect(line.points.allSatisfy { $0.y < 130 }, "no 216 kph spike")
        let during = GraphRenderer(context: context(shown: true), params: params).layout(at: 7, pointBudget: 101)
        #expect(during.traces.first?.noReadingNow == true)
        #expect(during.traces.first?.cursor == nil)
        let saved = GraphRenderer(context: context(shown: false), params: params).layout(at: 10, pointBudget: 101)
        #expect(saved.traces.first?.breaks.isEmpty == true)
        #expect(saved.traces.first?.points.contains { $0.y > 200 } == true, "a saved project draws the spike")
    }

    @Test func textAndBarsReadADash() {
        let shown = context(shown: true)
        func value(at time: Double) -> Double? {
            ChannelValue.display("speed", in: shown.sample(at: time), units: shown.units)
        }
        let text = TextDataRenderer(context: shown, params: TextDataParams(channel: "speed", label: "Speed"))
        #expect(text.valueText(for: value(at: 7)) == "--")
        #expect(text.valueText(for: value(at: 4)) != "--")
        let bar = BarRenderer(context: shown, params: BarParams(channel: "speed", label: ""))
        let rect = CGRect(x: 0, y: 0, width: 300, height: 40)
        #expect(bar.layout(in: rect, value: value(at: 7)).caption?.text.hasPrefix("--") == true)
        #expect(bar.layout(in: rect, value: value(at: 4)).caption?.text.hasPrefix("--") == false)
    }

    @Test func theStatCardsTopSpeedLeavesTheStretchesOutInANewProject() {
        func rows(shown: Bool, scope: StatCardScope, at time: Double) -> [String] {
            StatCardRenderer(context: context(shown: shown), params: StatCardParams(scope: scope)).rows(at: time)
                .filter { $0.label == "Top speed" }.map(\.value)
        }
        #expect(rows(shown: false, scope: .session, at: 5) == ["216 km/h"], "a saved project: the 60 m/s spike")
        #expect(rows(shown: true, scope: .session, at: 5) == ["126 km/h"], "35 m/s at the end")
        #expect(rows(shown: false, scope: .lapAtPlayhead, at: 2) == ["216 km/h"])
        #expect(rows(shown: true, scope: .lapAtPlayhead, at: 2) == ["72 km/h"], "lap 0: 20 m/s at 4 s")
    }

    @Test func anIndicatorOnSpeedIsOffWhereThereIsNoReading() {
        let params = IndicatorParams(channel: "speed", condition: .atLeast, threshold: 50, holdSeconds: 0)
        #expect(IndicatorRenderer(context: context(shown: false), params: params).isOn(at: 7))
        #expect(!IndicatorRenderer(context: context(shown: true), params: params).isOn(at: 7))
    }

    @Test func theMapPaintsNoColourWhereThereIsNoReading() throws {
        let scale = try #require(TrackMapRenderer.ChannelScale(session: Self.session(shown: true), identifier: "speed"))
        #expect(scale.value(at: 7) == nil)
        #expect(scale.value(at: 4) == 20)
        #expect(scale.high < 60, "the spike does not stretch the scale")
        let saved = try #require(
            TrackMapRenderer.ChannelScale(session: Self.session(shown: false), identifier: "speed"))
        #expect(saved.value(at: 7) == 60)
    }
}
