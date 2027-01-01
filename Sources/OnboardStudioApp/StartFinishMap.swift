import MediaKit
import ProjectModel
import RenderKit
import SwiftUI
import TelemetryKit

/// Where the car went in a session, for placing its start/finish line (#934): the whole drive, laps or none.
nonisolated struct StartFinishTrace: Sendable {
    let session: TelemetrySession
    let projection: TrackProjection
    let times: [Double]
    let points: [GeoPoint]

    /// `nil` for a session without a position.
    init?(of session: TelemetrySession) {
        guard let latitude = session[.latitude], let longitude = session[.longitude],
            let projection = TrackProjection(session: session, rotationDegrees: 0)
        else { return nil }
        self.session = session
        self.projection = projection
        times = latitude.times
        points = latitude.times.indices.map { index in
            GeoPoint(
                latitude: latitude.values[index],
                longitude: longitude.value(at: latitude.times[index]) ?? longitude.values.first ?? 0)
        }
    }

    /// The line across the car's way at `time`, as it was driving then.
    func line(at time: Double) -> LapLineSpec? {
        LapDetector.finishLine(at: time, in: session).map(LapLineSpec.init(suggested:))
    }

    /// The way the car goes where `line` is.
    func heading(of line: LapLineSpec) -> Double {
        TrackMapEditing.line(line, projection: projection, in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
            .headingDegrees
    }

    /// When the car was nearest to the middle of `line` in `range`.
    func time(nearest line: LapLineSpec, in range: ClosedRange<Double>) -> Double? {
        let across = cos(line.latitude * .pi / 180)
        func distance(_ index: Int) -> Double {
            hypot(points[index].latitude - line.latitude, (points[index].longitude - line.longitude) * across)
        }
        return times.indices.filter { range.contains(times[$0]) }.min { distance($0) < distance($1) }.map { times[$0] }
    }

    func point(at time: Double) -> GeoPoint? {
        guard let latitude = session[.latitude]?.value(at: time), let longitude = session[.longitude]?.value(at: time)
        else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }
}

/// The drive from above with the start/finish line and the circuit's gates on it (#934): a click on the track places
/// the line there, or a gate where those divide the lap, a drag moves one, a drag of either end turns it, and with the
/// map focused the arrow keys move the one last clicked a metre, ten with Shift. In runs there are two lines, the start
/// and the finish (#1021), and a click places the one that is missing, or the one last clicked. The best lap is drawn over the drive as the line stands, with where its sectors begin.
///
/// The geometry is the video editor's (`TrackMapEditing`), which draws a line exactly as wide as the one that
/// times the laps.
struct StartFinishMap: View {
    let editor: StartFinishEditor
    let trace: StartFinishTrace
    let preview: TimingPreview
    /// The moment the Position slider is at.
    let position: Double
    @Binding var zoom: Double
    var isFocused: FocusState<Bool>.Binding

    @State private var focus: CGPoint?
    @State private var gesture: Gesture?
    @State private var pinchStart: Double?

    private enum Gesture {
        case mark(StartFinishEditor.Selection, TrackMapEditing.Handle, moved: Bool)
        case pan(from: MapZoom)
        case press
    }

    static let zoomRange = 1.0...24.0
    /// How near the line or its ends a press must be to take it, and the track for a click to place it, points.
    static let reach: CGFloat = 10
    /// The ends are never nearer the middle than this, or a line of a few points could not be turned.
    static let handleDistance = 18.0
    /// As many points of the drive as are drawn.
    static let drawnPoints = 6000

    var body: some View {
        GeometryReader { geometry in
            let view = Viewport(trace: trace, camera: MapZoom(size: geometry.size, zoom: zoom, focus: focus))
            ZStack {
                Canvas { context, _ in draw(in: context, view: view) }
                sectorElements(view: view)
                gateElements(view: view)
                lineElement(.line, view: view)
                lineElement(.finish, view: view)
            }
            .contentShape(Rectangle())
            .gesture(drag(view: view))
            .simultaneousGesture(pinch)
            .onChange(of: zoom) { old, new in
                // Zooming in goes to what the arrow keys move, which is what there is to place precisely.
                if new <= 1 {
                    focus = nil
                } else if old <= 1, let line = editor.mark(editor.selected) ?? editor.line {
                    focus = view.base(of: line)
                }
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topTrailing) {
            MapZoomButtons(
                zoom: $zoom, range: Self.zoomRange, help: "Shows what you are placing closer, to place it precisely",
                identifier: "startFinish"
            )
            .padding(6)
        }
        .focusable()
        .focused(isFocused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard editor.mark(editor.selected) != nil else { return .ignored }
            let metres = press.modifiers.contains(.shift) ? 10.0 : 1.0
            switch press.key {
            case .leftArrow: editor.nudge(editor.selected, east: -metres, north: 0)
            case .rightArrow: editor.nudge(editor.selected, east: metres, north: 0)
            case .upArrow: editor.nudge(editor.selected, east: 0, north: metres)
            default: editor.nudge(editor.selected, east: 0, north: -metres)
            }
            return .handled
        }
        .onKeyPress(.space) {
            guard !editor.gates.isEmpty || editor.mark(.finish) != nil else { return .ignored }
            editor.selectNext(order)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            editor.isInRuns
                ? "Map of the drive with its start and its finish"
                : "Map of the drive with its start/finish line and sectors"
        )
        .accessibilityIdentifier("startFinish.map")
    }

    private var order: GateOrder { GateOrder(editor.gates, preview: preview) }

    // MARK: - Drawing

    private func draw(in context: GraphicsContext, view: Viewport) {
        let step = max(1, trace.points.count / Self.drawnPoints)
        var drive = Path()
        var best = Path()
        for index in stride(from: 0, to: trace.points.count, by: step) {
            let point = view.place(trace.points[index])
            if drive.isEmpty { drive.move(to: point) } else { drive.addLine(to: point) }
            guard let lap = preview.bestLap, lap.contains(trace.times[index]) else { continue }
            if best.isEmpty { best.move(to: point) } else { best.addLine(to: point) }
        }
        context.stroke(
            drive, with: .color(.secondary.opacity(preview.bestLap == nil ? 0.9 : 0.35)),
            style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        context.stroke(best, with: .color(.secondary), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        if editor.sectors.mode == .manual {
            let order = order
            for (index, gate) in editor.gates.enumerated() {
                draw(
                    gate, numbered: order.number(of: index), isSelected: editor.selected == .gate(index), context, view)
            }
        } else {
            for time in preview.sectorTimes { drawTick(at: time, in: context, view: view) }
        }
        if let here = trace.point(at: position) {
            let dot = Path(ellipseIn: CGRect(origin: view.place(here), size: .zero).insetBy(dx: -5, dy: -5))
            context.fill(dot, with: .color(.primary))
            context.stroke(dot, with: .color(Color(nsColor: .controlBackgroundColor)), lineWidth: 1.5)
        }
        for mark in [StartFinishEditor.Selection.line, .finish] {
            if let line = editor.mark(mark) { draw(mark, at: view.drawn(line), in: context) }
        }
    }

    private func drawTick(at time: Double, in context: GraphicsContext, view: Viewport) {
        guard let across = trace.line(at: time) else { return }
        let drawn = view.drawn(across, handles: 7)
        var tick = Path()
        tick.move(to: drawn.leftHandle)
        tick.addLine(to: drawn.rightHandle)
        context.stroke(tick, with: .color(.primary), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }

    /// A line at its true width, with its two ends to turn it by, filled where the arrow keys move it.
    private func draw(
        across line: TrackMapEditing.Line, in context: GraphicsContext, color: Color, width: Double, isSelected: Bool
    ) {
        var reach = Path()
        reach.move(to: line.leftHandle)
        reach.addLine(to: line.rightHandle)
        context.stroke(reach, with: .color(color), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        var drawn = Path()
        drawn.move(to: line.left)
        drawn.addLine(to: line.right)
        context.stroke(drawn, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        for end in [line.leftHandle, line.rightHandle] {
            let knob = Path(ellipseIn: CGRect(origin: end, size: .zero).insetBy(dx: -4, dy: -4))
            context.fill(knob, with: .color(isSelected ? color : Color(nsColor: .controlBackgroundColor)))
            context.stroke(knob, with: .color(color), lineWidth: 1.5)
        }
    }

    private func draw(
        _ gate: LapLineSpec, numbered number: Int, isSelected: Bool, _ context: GraphicsContext, _ view: Viewport
    ) {
        let line = view.drawn(gate)
        draw(across: line, in: context, color: .primary, width: 3, isSelected: isSelected)
        draw("\(number)", beside: line, in: context, clear: 12)
    }

    /// Beyond the right-hand end, clear of the knob; beyond the other where that is off the map.
    private func draw(
        _ words: String, beside line: TrackMapEditing.Line, in context: GraphicsContext, clear distance: Double
    ) {
        func place(beyond end: CGPoint) -> CGPoint {
            let (dx, dy) = (end.x - line.centre.x, end.y - line.centre.y)
            let length = max(hypot(dx, dy), 1)
            return CGPoint(x: end.x + dx / length * distance, y: end.y + dy / length * distance)
        }
        let text = context.resolve(Text(words).font(.caption.weight(.semibold)).foregroundStyle(.primary))
        let size = text.measure(in: CGSize(width: 200, height: 50))
        let room = context.clipBoundingRect.insetBy(dx: size.width / 2, dy: size.height / 2)
        let places = [line.rightHandle, line.leftHandle].map(place(beyond:))
        context.draw(text, at: places.first(where: room.contains) ?? places[0])
    }

    /// The start/finish line, or the start or the finish of runs by its name, with an arrow the way the car goes.
    private func draw(
        _ mark: StartFinishEditor.Selection, at line: TrackMapEditing.Line, in context: GraphicsContext
    ) {
        // With no gates and no finish it is the only thing there is to move.
        draw(
            across: line, in: context, color: .accentColor, width: 4,
            isSelected: (!editor.gates.isEmpty || editor.isInRuns) && editor.selected == mark)
        if let name = editor.nameOnMap(of: mark) { draw(name, beside: line, in: context, clear: 24) }
        // North is up, so a heading is an angle clockwise from straight up.
        let heading = line.headingDegrees * .pi / 180
        func along(_ length: Double, _ side: Double = 0) -> CGPoint {
            CGPoint(
                x: line.centre.x + sin(heading) * length + cos(heading) * side,
                y: line.centre.y - cos(heading) * length + sin(heading) * side)
        }
        var arrow = Path()
        arrow.move(to: line.centre)
        arrow.addLine(to: along(18))
        arrow.move(to: along(12, -4))
        arrow.addLine(to: along(18))
        arrow.addLine(to: along(12, 4))
        context.stroke(arrow, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }
}

// MARK: - For VoiceOver and the UI tests

extension StartFinishMap {
    /// The start/finish line, or in runs the start or the finish.
    @ViewBuilder private func lineElement(_ mark: StartFinishEditor.Selection, view: Viewport) -> some View {
        if let line = editor.mark(mark) {
            let drawn = view.drawn(line)
            Color.clear
                .frame(width: 20, height: 20)
                .position(drawn.centre)
                .allowsHitTesting(false)
                .accessibilityElement()
                // Where it is goes in the label: macOS gives a value only to controls that have one.
                .accessibilityLabel(
                    String(
                        format: "%@, %.6f, %.6f, heading %.0f degrees",
                        editor.isInRuns ? editor.title(of: mark) : "Start/finish line", line.latitude, line.longitude,
                        drawn.headingDegrees)
                )
                .accessibilityAdjustableAction { direction in
                    // On the way the car goes, and back.
                    let metres = direction == .increment ? 1.0 : -1.0
                    let heading = drawn.headingDegrees * .pi / 180
                    editor.nudge(mark, east: sin(heading) * metres, north: cos(heading) * metres)
                }
                .accessibilityAction(named: "Turn Clockwise") { editor.turn(mark, by: 5, from: drawn.headingDegrees) }
                .accessibilityAction(named: "Turn Anticlockwise") {
                    editor.turn(mark, by: -5, from: drawn.headingDegrees)
                }
                .accessibilityAddTraits(editor.isInRuns && editor.selected == mark ? .isSelected : [])
                .accessibilityIdentifier(
                    mark == .finish ? "startFinish.finish" : editor.isInRuns ? "startFinish.start" : "startFinish.line")
        }
    }

    private func gateElements(view: Viewport) -> some View {
        let order = order
        return ForEach(Array(editor.gates.enumerated()), id: \.offset) { index, gate in
            let drawn = view.drawn(gate)
            Color.clear
                .frame(width: 20, height: 20)
                .position(drawn.centre)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel(
                    String(
                        format: "Gate %d, %.6f, %.6f, heading %.0f degrees", order.number(of: index), gate.latitude,
                        gate.longitude, drawn.headingDegrees)
                )
                .accessibilityAdjustableAction { direction in
                    let metres = direction == .increment ? 1.0 : -1.0
                    let heading = drawn.headingDegrees * .pi / 180
                    editor.nudgeGate(index, east: sin(heading) * metres, north: cos(heading) * metres)
                }
                .accessibilityAction(named: "Turn Clockwise") {
                    editor.turnGate(index, by: 5, from: drawn.headingDegrees)
                }
                .accessibilityAction(named: "Turn Anticlockwise") {
                    editor.turnGate(index, by: -5, from: drawn.headingDegrees)
                }
                .accessibilityAddTraits(editor.selected == .gate(index) ? .isSelected : [])
                .accessibilityAction(named: "Remove") { editor.removeGate(at: index) }
                .accessibilityIdentifier("startFinish.gate.\(order.number(of: index))")
        }
    }

    /// Where the sectors begin; a gate says that itself.
    private func sectorElements(view: Viewport) -> some View {
        ForEach(Array((editor.gates.isEmpty ? preview.sectorTimes : []).enumerated()), id: \.offset) { index, time in
            if let here = trace.point(at: time) {
                Color.clear
                    .frame(width: 14, height: 14)
                    .position(view.place(here))
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel("Sector \(index + 2) begins")
                    .accessibilityIdentifier("startFinish.sector.\(index + 2)")
            }
        }
    }

    // MARK: - Pointer

    /// What a press at `point` takes: the one the arrow keys move before the others, which may lie under it.
    private func mark(
        at point: CGPoint, view: Viewport
    ) -> (mark: StartFinishEditor.Selection, handle: TrackMapEditing.Handle)? {
        for mark in [editor.selected, .line, .finish] + editor.gates.indices.map(StartFinishEditor.Selection.gate) {
            if let line = editor.mark(mark),
                let handle = TrackMapEditing.handle(at: point, of: view.drawn(line), tolerance: Self.reach)
            {
                return (mark, handle)
            }
        }
        return nil
    }

    private func drag(view: Viewport) -> some SwiftUI.Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let isMoved = hypot(value.translation.width, value.translation.height) >= 3
                switch gesture {
                case nil:
                    if let (mark, handle) = mark(at: value.startLocation, view: view) {
                        gesture = .mark(mark, handle, moved: false)
                        editor.selected = mark
                    } else {
                        gesture = zoom > 1 ? .pan(from: view.camera) : .press
                    }
                    isFocused.wrappedValue = true
                case .mark(let mark, let handle, let moved):
                    guard isMoved || moved, let line = editor.mark(mark) else { return }
                    editor.drag(
                        mark,
                        to: TrackMapEditing.dragged(
                            line, handle: handle, to: value.location, projection: trace.projection, in: view.bounds))
                    gesture = .mark(mark, handle, moved: true)
                case .pan(let from): focus = from.panned(by: value.translation)
                case .press: break
                }
            }
            .onEnded { value in
                defer { gesture = nil }
                switch gesture {
                case .mark(let mark, let handle, let moved):
                    guard moved else { return editor.click(on: mark) }
                    editor.endDrag(name: "\(handle == .body ? "Move" : "Turn") \(editor.title(of: mark))")
                case .pan, .press:
                    guard hypot(value.translation.width, value.translation.height) < 3,
                        let index = LineReach.index(
                            near: value.location, on: trace.points.map(view.place), within: Self.reach)
                    else { return }
                    if editor.clickAddsGate {
                        editor.addGate(at: trace.times[index], on: trace, preview: preview)
                    } else if let line = trace.line(at: trace.times[index]) {
                        if editor.isInRuns { editor.place(line, as: editor.nextPlaced) } else { editor.place(line) }
                    }
                case nil: break
                }
            }
    }

    private var pinch: some SwiftUI.Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? zoom
                pinchStart = start
                zoom = min(max(start * value.magnification, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
            }
            .onEnded { _ in pinchStart = nil }
    }

    /// The drive on the map at the current zoom: the whole of it is drawn in a rectangle that is the map's own,
    /// made larger about the point looked at.
    private struct Viewport {
        let trace: StartFinishTrace
        let camera: MapZoom

        var bounds: CGRect {
            CGRect(
                origin: camera.place(.zero),
                size: CGSize(width: camera.size.width * camera.zoom, height: camera.size.height * camera.zoom))
        }

        func place(_ point: GeoPoint) -> CGPoint {
            trace.projection.point(latitude: point.latitude, longitude: point.longitude, in: bounds)
        }

        func drawn(_ line: LapLineSpec, handles: Double = StartFinishMap.handleDistance) -> TrackMapEditing.Line {
            TrackMapEditing.line(line, projection: trace.projection, in: bounds, minimumHandleDistance: handles)
        }

        /// Where `line` is in the drawing at no zoom, to look at.
        func base(of line: LapLineSpec) -> CGPoint {
            trace.projection.point(
                latitude: line.latitude, longitude: line.longitude, in: CGRect(origin: .zero, size: camera.size))
        }
    }
}
