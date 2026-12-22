import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// The aerial photo with the best lap's line and the circuit's two edges on it (#918), where the driver
/// drags an edge to where the tarmac ends.
///
/// An edge that is known is a whole line, a stretch to check a dashed one and Replay's own estimate a dotted
/// one, so they are told apart without their colours. With the map focused ← and → go along the edge, Shift
/// ten places at a time, and ↑ and ↓ move it out and in. The map zooms with a pinch or its buttons and pans
/// by dragging off the edges, as Name Turns…' does.
struct TrackEdgeMap: View {
    @Bindable var editor: TrackEdgeEditor
    let photo: AerialPhoto
    let unit: TelemetryUnit
    /// How far the map is zoomed in, 1 the whole circuit.
    @Binding var zoom: Double
    /// The stretch to bring into view, a new one each time it is asked for.
    let shown: Shown?
    /// Whether the map has the keyboard.
    var isFocused: FocusState<Bool>.Binding

    /// The point of the whole circuit's drawing at the middle of the map, when zoomed.
    @State private var focus: CGPoint?
    @State private var gesture: Gesture?
    /// Whether the pointer is down, which SwiftUI takes back itself when it cancels a drag and says nothing.
    @GestureState private var isPressed = false
    /// The zoom when a pinch began.
    @State private var pinchStart: Double?

    /// A request to go to a stretch: Previous and Next, also when there is only the one to go to.
    struct Shown: Equatable {
        let id = UUID()
        let station: Int
        let metres: Double
    }

    private enum Gesture {
        case edge(TrackEdgeEditor.Spot, from: Double, moved: Bool)
        case pan(from: MapZoom)
        case press
    }

    static let zoomRange = 1.0...20.0
    /// How near an edge a press must be to take it, points.
    static let reach: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let view = Viewport(
                offsets: editor.offsets, extent: photo.extent,
                camera: MapZoom(size: geometry.size, zoom: zoom, focus: focus))
            ZStack {
                // A layer of its own, so a drag of an edge draws the lines again and not the photo.
                Image(decorative: photo.background.image, scale: 1).resizable()
                    .frame(width: view.photo.width, height: view.photo.height)
                    .position(x: view.photo.midX, y: view.photo.midY)
                Canvas { context, _ in draw(in: context, view: view) }
                ForEach([TrackEdges.Side.left, .right], id: \.self) { side in edgeElement(side, view: view) }
                ForEach(Array(editor.stretches.enumerated()), id: \.offset) { index, stretch in
                    stretchElement(stretch, number: index + 1, view: view)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(view: view))
            .onChange(of: isPressed) {
                // Ended, or taken away by a pinch or by the window losing the pointer.
                guard !isPressed else { return }
                editor.endDrag()
                gesture = nil
            }
            .simultaneousGesture(pinch)
            .onChange(of: editor.selected) { _, selected in follow(selected, view: view) }
            .onChange(of: zoom) { _, zoom in if zoom <= 1 { focus = nil } }
            .onChange(of: shown) { _, shown in show(shown, view: view) }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topTrailing) {
            MapZoomButtons(
                zoom: $zoom, range: Self.zoomRange, help: "Shows the edges closer, to place them precisely",
                identifier: "edges"
            )
            .padding(6)
        }
        .focusable()
        .focused(isFocused)
        .focusEffectDisabled(false)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
            let places = press.modifiers.contains(.shift) ? 10 : 1
            editor.step(by: press.key == .rightArrow ? places : -places)
            return .handled
        }
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard editor.selected != nil else { return .ignored }
            let metres =
                press.modifiers.contains(.shift) ? TrackEdgeEditor.largeNudgeMeters : TrackEdgeEditor.nudgeMeters
            editor.nudgeSelected(by: press.key == .upArrow ? metres : -metres)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Aerial photo of the circuit with its edges")
        .accessibilityIdentifier("edges.map")
    }

    // MARK: - Drawing

    private func draw(in context: GraphicsContext, view: Viewport) {
        let isClosed = editor.line.isClosed
        stroke(Self.path(view.line, isClosed: isClosed), as: .lap, in: context)
        for side in [TrackEdges.Side.left, .right] {
            let places = editor.offsets[side]
            let points = view.edge(side)
            for standing in [EdgeOffsets.Standing.estimated, .uncertain, .known] {
                for run in editor.line.runs(where: { places[$0].standing == standing }) {
                    // On to the first place of the next run, so the edge has no holes between them.
                    let count = run.count == points.count ? run.count : run.count + 1
                    let stations = (0..<count).compactMap { editor.line.station(run.first, movedBy: $0) }
                    let path = Self.path(stations.map { points[$0] }, isClosed: isClosed && run.count == points.count)
                    stroke(path, as: EdgeStroke(standing), in: context)
                }
            }
        }
        guard let spot = editor.selected else { return }
        let at = view.edge(spot.side)[spot.station]
        let across = view.metre(at: spot)
        let length = max(hypot(across.dx, across.dy), 0.001)
        let tick = CGVector(dx: across.dx / length * 16, dy: across.dy / length * 16)
        var line = Path()
        line.move(to: CGPoint(x: at.x - tick.dx, y: at.y - tick.dy))
        line.addLine(to: CGPoint(x: at.x + tick.dx, y: at.y + tick.dy))
        let disc = Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12))
        context.stroke(line, with: .color(.white), lineWidth: 4)
        context.stroke(line, with: .color(.accentColor), lineWidth: 2)
        context.fill(disc, with: .color(.accentColor))
        context.stroke(disc, with: .color(.white), lineWidth: 2)
    }

    private static func path(_ points: [CGPoint], isClosed: Bool) -> Path {
        var path = Path()
        path.addLines(points)
        if isClosed { path.closeSubpath() }
        return path
    }

    /// Each line on a darker one, to be seen on any ground.
    private func stroke(_ path: Path, as kind: EdgeStroke, in context: GraphicsContext) {
        context.stroke(path, with: .color(.black.opacity(0.55)), style: kind.style(widerBy: 2))
        context.stroke(path, with: .color(kind.colour), style: kind.style(widerBy: 0))
    }

    // MARK: - Pointer

    private func drag(view: Viewport) -> some SwiftUI.Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { value in
                switch gesture {
                case nil:
                    if let spot = view.spot(near: value.startLocation, within: Self.reach) {
                        editor.beginDrag()
                        gesture = .edge(spot, from: editor.offset(at: spot), moved: false)
                        editor.selected = spot
                    } else {
                        gesture = zoom > 1 ? .pan(from: view.camera) : .press
                    }
                    isFocused.wrappedValue = true
                case .edge(let spot, let from, _):
                    guard hypot(value.translation.width, value.translation.height) >= 2 else { return }
                    // Sideways only: how far the pointer went along the place's own way across.
                    let across = view.metre(at: spot)
                    let squared = across.dx * across.dx + across.dy * across.dy
                    guard squared > 0 else { return }
                    let along = value.translation.width * across.dx + value.translation.height * across.dy
                    editor.drag(spot, to: from + along / squared)
                    gesture = .edge(spot, from: from, moved: true)
                case .pan(let from): focus = from.panned(by: value.translation)
                case .press: break
                }
            }
            .onEnded { value in
                defer { gesture = nil }
                switch gesture {
                case .edge(_, _, let moved):
                    if moved { editor.endDrag() }
                case .pan, .press:
                    if hypot(value.translation.width, value.translation.height) < 3 { editor.selected = nil }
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

    /// Keeps the selected place in view when the keyboard moves it out of a zoomed map.
    private func follow(_ selected: TrackEdgeEditor.Spot?, view: Viewport) {
        guard zoom > 1, gesture == nil, let selected else { return }
        let at = view.edge(selected.side)[selected.station]
        guard !CGRect(origin: .zero, size: view.camera.size).insetBy(dx: 30, dy: 30).contains(at) else { return }
        focus = view.camera.clamped(view.wholeLine[selected.station])
    }

    /// Goes to a stretch, near enough to see where the tarmac ends beside it.
    private func show(_ shown: Shown?, view: Viewport) {
        guard let shown, view.pointsPerMetre > 0 else { return }
        let metres = max(shown.metres * 1.3, 120)
        let near = min(view.camera.size.width, view.camera.size.height) / metres / view.pointsPerMetre
        zoom = min(max(zoom, near), Self.zoomRange.upperBound)
        focus = view.camera.clamped(view.wholeLine[shown.station])
    }
}

// MARK: - For VoiceOver, and the UI tests

extension TrackEdgeMap {
    /// The edge as something to adjust: where it is at the place selected on it, which it moves in and out.
    private func edgeElement(_ side: TrackEdges.Side, view: Viewport) -> some View {
        let spot = TrackEdgeEditor.Spot(
            side: side, station: editor.selected.flatMap { $0.side == side ? $0.station : nil } ?? 0)
        return element(at: view.edge(side)[spot.station], label: editor.words(for: spot, in: unit), spot: spot)
            .accessibilityAddTraits(editor.selected == spot ? .isSelected : [])
            .accessibilityAction(named: "Further Along the Track") { go(from: spot, by: 5) }
            .accessibilityAction(named: "Back Along the Track") { go(from: spot, by: -5) }
            .accessibilityIdentifier("edges.edge.\(side.rawValue)")
    }

    private func stretchElement(_ stretch: TrackEdgeEditor.Stretch, number: Int, view: Viewport) -> some View {
        let station = editor.line.station(stretch.first, movedBy: stretch.count / 2) ?? stretch.first
        let spot = TrackEdgeEditor.Spot(side: stretch.side, station: station)
        return element(
            at: view.edge(stretch.side)[station], label: editor.words(for: stretch, in: unit), spot: spot
        )
        .accessibilityAction(named: "Looks Right") {
            editor.selected = spot
            editor.confirmSelectedStretch()
        }
        .accessibilityIdentifier("edges.stretch.\(number)")
    }

    private func element(at point: CGPoint, label: String, spot: TrackEdgeEditor.Spot) -> some View {
        Color.clear
            .frame(width: 24, height: 24)
            .position(point)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAdjustableAction { direction in
                editor.selected = spot
                editor.nudgeSelected(
                    by: direction == .increment ? TrackEdgeEditor.nudgeMeters : -TrackEdgeEditor.nudgeMeters)
            }
            .accessibilityAction(named: "Select") { editor.selected = spot }
    }

    private func go(from spot: TrackEdgeEditor.Spot, by places: Int) {
        editor.selected = spot
        editor.step(by: places)
    }
}

// MARK: - How the lines look

/// The lap's line and an edge as each is drawn on the map and in its legend.
enum EdgeStroke: CaseIterable {
    case known, uncertain, estimated, lap

    init(_ standing: EdgeOffsets.Standing) {
        switch standing {
        case .known: self = .known
        case .uncertain: self = .uncertain
        case .estimated: self = .estimated
        }
    }

    /// On a photo, which is the same in light and dark, so not the interface's own colours.
    var colour: Color {
        switch self {
        case .known: .yellow
        case .uncertain, .estimated: .orange
        case .lap: .white
        }
    }

    func style(widerBy extra: CGFloat) -> StrokeStyle {
        switch self {
        case .known: StrokeStyle(lineWidth: 2 + extra, lineJoin: .round)
        case .uncertain: StrokeStyle(lineWidth: 3 + extra, lineJoin: .round, dash: [8, 5])
        case .estimated: StrokeStyle(lineWidth: 2.5 + extra, lineJoin: .round, dash: [2, 4])
        case .lap: StrokeStyle(lineWidth: 1 + extra / 2, lineJoin: .round)
        }
    }

    var title: String {
        switch self {
        case .known: "Edge"
        case .uncertain: "To check"
        case .estimated: "Estimated"
        case .lap: "Your best lap"
        }
    }
}

// MARK: - Where things are on the map

extension TrackEdgeMap {
    /// The photo, the lap and the edges on the map at the current zoom.
    struct Viewport {
        let camera: MapZoom
        /// Where the photo lies.
        let photo: CGRect
        /// The lap in the whole circuit's drawing, fitted to the map.
        let wholeLine: [CGPoint]
        /// The lap and the edges where they are drawn.
        let line: [CGPoint]
        private let left: [CGPoint]
        private let right: [CGPoint]
        /// A metre to the right at each station, on the map.
        private let rights: [CGVector]
        /// In the whole drawing.
        let pointsPerMetre: Double

        init(offsets: EdgeOffsets, extent: GeoBox, camera: MapZoom) {
            self.camera = camera
            let track = offsets.line
            let laps = (0..<track.count).map { track.place(.right, 0, at: $0) }
            let projection = TurnMap.Projection(path: laps, size: camera.size, inset: 30)
            func whole(_ place: GeoPoint) -> CGPoint { projection?.place(place) ?? .zero }
            func edge(_ side: TrackEdges.Side) -> [CGPoint] {
                offsets[side].enumerated().map { camera.place(whole(track.place(side, $1.offset, at: $0))) }
            }
            let wholeLine = laps.map(whole)
            let line = wholeLine.map(camera.place)
            self.wholeLine = wholeLine
            self.line = line
            left = edge(.left)
            right = edge(.right)
            rights = line.indices.map { index in
                let next = camera.place(whole(track.place(.right, 1, at: index)))
                return CGVector(dx: next.x - line[index].x, dy: next.y - line[index].y)
            }
            pointsPerMetre = projection?.scale ?? 0
            let corner = camera.place(whole(GeoPoint(latitude: extent.north, longitude: extent.west)))
            let opposite = camera.place(whole(GeoPoint(latitude: extent.south, longitude: extent.east)))
            photo = CGRect(x: corner.x, y: corner.y, width: opposite.x - corner.x, height: opposite.y - corner.y)
        }

        func edge(_ side: TrackEdges.Side) -> [CGPoint] { side == .left ? left : right }

        /// A metre away from the lap at a place on an edge, on the map.
        func metre(at spot: TrackEdgeEditor.Spot) -> CGVector {
            let right = rights[spot.station]
            return spot.side == .right ? right : CGVector(dx: -right.dx, dy: -right.dy)
        }

        /// The place on either edge nearest `location`, when the edge is drawn within `reach` of it.
        func spot(near location: CGPoint, within reach: CGFloat) -> TrackEdgeEditor.Spot? {
            [TrackEdges.Side.left, .right].compactMap { side -> (spot: TrackEdgeEditor.Spot, away: CGFloat)? in
                let points = edge(side)
                guard let index = LineReach.index(near: location, on: points, within: reach) else { return nil }
                return (
                    .init(side: side, station: index),
                    hypot(points[index].x - location.x, points[index].y - location.y)
                )
            }
            .min { $0.away < $1.away }?.spot
        }
    }
}
