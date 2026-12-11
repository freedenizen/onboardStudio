import ProjectModel
import SwiftUI
import TelemetryKit

/// The circuit from above, drawn from one lap, with its turns named where they are (#550), and
/// where the driver adds, moves and removes them (#794).
///
/// A click on the line adds a turn there — where it will go is shown under the pointer before
/// the click (#819) — a turn's marker drags along the line; a right-click on a turn the driver
/// added removes it. With the map focused the arrow keys move the selected turn
/// along the lap — Shift for ten times as far — and Delete removes one that was added. The map
/// zooms with a pinch or its buttons, centred on the selected turn, and pans by dragging off the
/// line.
struct TurnMap: View {
    @Bindable var editor: TurnEditor
    /// How far the map is zoomed in, 1 the whole circuit.
    @Binding var zoom: Double
    /// Whether the map has the keyboard.
    var isFocused: FocusState<Bool>.Binding

    /// The point of the whole circuit's drawing at the middle of the map, when zoomed.
    @State private var focus: CGPoint?
    /// What the pointer is doing: pressing a marker, dragging the map, or a press not yet either.
    @State private var gesture: Gesture?
    /// The turn under the pointer, for its context menu.
    @State private var hovered: TurnEditor.Turn.ID?
    /// The point of the lap a click would add a turn at, while the pointer is within reach of the
    /// line and not on a turn (#819): shown before the click, so a click that would add nothing can
    /// be told before it is made.
    @State private var ghost: Int?
    /// The zoom when a pinch began.
    @State private var pinchStart: Double?

    private enum Gesture {
        case turn(TurnEditor.Turn.ID, moved: Bool)
        case pan(from: CGPoint)
        case press
    }

    static let zoomRange = 1.0...12.0
    /// How near a marker a press must be to take it, points.
    static let markerReach: CGFloat = 12
    /// How near the line a click must be to add a turn there, points, measured to the line drawn
    /// (#819). Kept at 10: a band 20 points wide is as tall as a standard control, the ghost marker
    /// shows where a click lands before it is made, and on a small map two stretches of a hairpin
    /// lie closer than a wider reach, which would add the turn to the wrong one.
    static let lineReach: CGFloat = 10

    var body: some View {
        GeometryReader { geometry in
            let view = Viewport(path: editor.path, size: geometry.size, zoom: zoom, focus: focus)
            ZStack {
                Canvas { context, _ in draw(in: context, view: view) }
                ForEach(editor.turns) { turn in marker(for: turn, view: view) }
            }
            .contentShape(Rectangle())
            .gesture(drag(view: view))
            .simultaneousGesture(pinch)
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hovered = view.turn(near: location, in: editor)
                    // Not while a marker is dragged or the map panned: the click is not adding.
                    ghost =
                        hovered == nil && gesture == nil ? view.index(near: location, within: Self.lineReach) : nil
                case .ended:
                    hovered = nil
                    ghost = nil
                }
            }
            .contextMenu { contextMenu }
            .onChange(of: editor.selected) { _, selected in follow(selected, view: view) }
            .onChange(of: zoom) { ghost = nil }
            .onChange(of: editor.turns.count) { ghost = nil }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topTrailing) { zoomButtons.padding(6) }
        .focusable()
        .focused(isFocused)
        .focusEffectDisabled(false)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard editor.selected != nil else { return .ignored }
            let forward = press.key == .rightArrow || press.key == .upArrow
            let steps = press.modifiers.contains(.shift) ? 10 : 1
            editor.nudgeSelected(by: forward ? steps : -steps)
            return .handled
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard let id = editor.selected, editor.turns.first(where: { $0.id == id })?.isAdded == true else {
                return .ignored
            }
            editor.remove(id)
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Map of the circuit with its turns")
        .accessibilityIdentifier("turns.map")
    }

    // MARK: - Drawing

    private func draw(in context: GraphicsContext, view: Viewport) {
        var line = Path()
        for (index, point) in view.points.enumerated() {
            if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
        }
        context.stroke(line, with: .color(.secondary), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        if let ghost, view.points.indices.contains(ghost) {
            // Where a click adds a turn: a dashed ring, as an added turn is drawn, with a plus.
            let at = view.points[ghost]
            let radius: CGFloat = 9
            let ring = Path(
                ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius))
            context.fill(ring, with: .color(Color(nsColor: .controlBackgroundColor).opacity(0.8)))
            context.stroke(ring, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
            context.draw(
                Text(Image(systemName: "plus")).font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor), at: at
            )
        }
        for turn in editor.turns {
            let at = view.points[turn.apex]
            let isSelected = turn.id == editor.selected
            let radius: CGFloat = isSelected ? 11 : 9
            let disc = Path(
                ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius))
            context.fill(disc, with: .color(isSelected ? .accentColor : Color(nsColor: .controlBackgroundColor)))
            // An added turn is drawn with a dashed ring: the laps do not find it on their own.
            let ring = turn.isAdded ? StrokeStyle(lineWidth: 1.5, dash: [3, 2]) : StrokeStyle(lineWidth: 1)
            context.stroke(disc, with: .color(isSelected ? .accentColor : .secondary), style: ring)
            let label = turn.label.trimmingCharacters(in: .whitespaces)
            context.draw(
                Text(label.isEmpty ? "·" : label).font(.caption2.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.white : Color.primary),
                at: at)
        }
    }

    /// An element for each turn, where its marker is drawn, for VoiceOver and the UI tests: it is
    /// named, says where on the lap it is, and moves with the adjust gesture.
    private func marker(for turn: TurnEditor.Turn, view: Viewport) -> some View {
        let label = turn.label.trimmingCharacters(in: .whitespaces)
        let name = label.isEmpty ? turn.placeholder : label
        return Color.clear
            .frame(width: 2 * Self.markerReach, height: 2 * Self.markerReach)
            .position(view.points[turn.apex])
            .allowsHitTesting(false)
            .accessibilityElement()
            // Where it is goes in the label: macOS gives a value only to controls that have one.
            .accessibilityLabel(
                "Turn \(name), \(Int(editor.distance(of: turn).rounded())) metres into the lap"
                    + (turn.isAdded ? ", added" : "")
            )
            .accessibilityAddTraits(turn.id == editor.selected ? .isSelected : [])
            .accessibilityAdjustableAction { direction in
                editor.selected = turn.id
                editor.nudgeSelected(by: direction == .increment ? 1 : -1)
            }
            .accessibilityAction(named: "Select") { editor.selected = turn.id }
            .accessibilityActions {
                if turn.isAdded { Button("Remove Turn") { editor.remove(turn.id) } }
            }
            .accessibilityIdentifier("turns.marker.\(name)")
    }

    // MARK: - Pointer

    private func drag(view: Viewport) -> some SwiftUI.Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                switch gesture {
                case nil:
                    ghost = nil
                    if let id = view.turn(near: value.startLocation, in: editor) {
                        editor.selected = id
                        gesture = .turn(id, moved: false)
                    } else if zoom > 1 {
                        gesture = .pan(from: view.focus)
                    } else {
                        gesture = .press
                    }
                    isFocused.wrappedValue = true
                case .turn(let id, _):
                    guard hypot(value.translation.width, value.translation.height) >= 3,
                        let current = editor.turns.first(where: { $0.id == id }),
                        let point = view.index(near: value.location, from: current.apex)
                    else { return }
                    editor.drag(id, to: point)
                    gesture = .turn(id, moved: true)
                case .pan(let from):
                    focus = view.clamped(
                        CGPoint(
                            x: from.x - value.translation.width / zoom, y: from.y - value.translation.height / zoom))
                case .press:
                    break
                }
            }
            .onEnded { value in
                defer { gesture = nil }
                let isClick = hypot(value.translation.width, value.translation.height) < 3
                switch gesture {
                case .turn(_, let moved):
                    if moved { editor.endDrag() }
                case .pan, .press:
                    // A click off the turns, on the line, adds a turn there. The press only gave the
                    // map the keyboard (`onChanged`); the same click adds the turn on release, so a
                    // first click is not spent on focus (#819).
                    guard isClick else { return }
                    if let index = view.index(near: value.location, within: Self.lineReach) {
                        editor.addTurn(at: index)
                    } else {
                        editor.selected = nil
                    }
                case nil:
                    break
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

    @ViewBuilder private var contextMenu: some View {
        if let id = hovered ?? editor.selected, let turn = editor.turns.first(where: { $0.id == id }), turn.isAdded {
            let label = turn.label.trimmingCharacters(in: .whitespaces)
            Button(label.isEmpty ? "Remove Turn" : "Remove Turn \(label)") { editor.remove(id) }
        }
        Button("Add Turn") { editor.addTurnAfterSelected() }
    }

    private var zoomButtons: some View {
        HStack(spacing: 2) {
            Button {
                zoom = max(zoom / 1.5, Self.zoomRange.lowerBound)
                if zoom == 1 { focus = nil }
            } label: {
                Label("Zoom Out", systemImage: "minus.magnifyingglass")
            }
            .disabled(zoom <= Self.zoomRange.lowerBound)
            .help("Shows more of the circuit")
            .accessibilityIdentifier("turns.zoomOut")
            Button {
                zoom = min(zoom * 1.5, Self.zoomRange.upperBound)
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .disabled(zoom >= Self.zoomRange.upperBound)
            .help("Shows the selected turn closer, to place it precisely")
            .accessibilityIdentifier("turns.zoomIn")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.accessoryBar)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }

    /// Keeps the selected turn in view when zoomed in.
    private func follow(_ selected: TurnEditor.Turn.ID?, view: Viewport) {
        guard zoom > 1, let turn = editor.turns.first(where: { $0.id == selected }) else { return }
        let at = view.points[turn.apex]
        guard !CGRect(origin: .zero, size: view.size).insetBy(dx: 30, dy: 30).contains(at) else { return }
        focus = view.clamped(view.base[turn.apex])
    }
}

// MARK: - Where things are on the map

extension TurnMap {
    /// The lap on the map at the current zoom.
    struct Viewport {
        let size: CGSize
        let zoom: Double
        /// The whole circuit's drawing, fitted to the map.
        let base: [CGPoint]
        /// The same, zoomed about `focus`: where each point of the lap is drawn.
        let points: [CGPoint]
        let focus: CGPoint

        init(path: CornerDetector.Path, size: CGSize, zoom: Double, focus: CGPoint?) {
            self.size = size
            self.zoom = zoom
            let positions = (0..<path.count).map {
                GeoPoint(latitude: path.latitude[$0], longitude: path.longitude[$0])
            }
            let projection = Projection(path: positions, size: size, inset: 18)
            base = positions.map { projection?.place($0) ?? .zero }
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let focus = zoom > 1 ? (focus ?? middle) : middle
            self.focus = focus
            points = base.map { point in
                CGPoint(x: (point.x - focus.x) * zoom + middle.x, y: (point.y - focus.y) * zoom + middle.y)
            }
        }

        /// `point` of the whole drawing, kept where the zoomed map still shows the circuit.
        func clamped(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(max(point.x, 0), size.width), y: min(max(point.y, 0), size.height))
        }

        /// The turn whose marker is under `location`, the nearest when two overlap.
        @MainActor func turn(near location: CGPoint, in editor: TurnEditor) -> TurnEditor.Turn.ID? {
            editor.turns
                .map { ($0.id, hypot(points[$0.apex].x - location.x, points[$0.apex].y - location.y)) }
                .filter { $0.1 <= TurnMap.markerReach }
                .min { $0.1 < $1.1 }?.0
        }

        /// The point of the lap nearest `location`, if the line drawn through them passes within
        /// `reach` of it — measured to the line, not to its points, which stand further apart than
        /// the reach once the map is zoomed in (#819).
        func index(near location: CGPoint, within reach: CGFloat) -> Int? {
            LineReach.index(near: location, on: points, within: reach)
        }

        /// The point of the lap nearest `location` among those within about 300 m of `index`
        /// either way, so a turn dragged along the line does not jump to a stretch beside it.
        func index(near location: CGPoint, from index: Int) -> Int? {
            let window = 60
            let candidates = (-window...window).map { (index + $0 + points.count) % points.count }
            return candidates.min { distance($0, location) < distance($1, location) }
        }

        private func distance(_ index: Int, _ location: CGPoint) -> CGFloat {
            hypot(points[index].x - location.x, points[index].y - location.y)
        }
    }

    /// Latitude and longitude onto the canvas, north up, the same scale both ways.
    struct Projection {
        let minLatitude: Double
        let minLongitude: Double
        let metresPerDegreeLongitude: Double
        let scale: Double
        let origin: CGPoint
        let height: Double

        init?(path: [GeoPoint], size: CGSize, inset: Double) {
            guard let first = path.first else { return nil }
            var low = first
            var high = first
            for point in path {
                low = GeoPoint(
                    latitude: min(low.latitude, point.latitude), longitude: min(low.longitude, point.longitude))
                high = GeoPoint(
                    latitude: max(high.latitude, point.latitude), longitude: max(high.longitude, point.longitude))
            }
            let metresPerDegreeLatitude = 111_195.0
            metresPerDegreeLongitude = metresPerDegreeLatitude * cos((low.latitude + high.latitude) / 2 * .pi / 180)
            let width = (high.longitude - low.longitude) * metresPerDegreeLongitude
            height = (high.latitude - low.latitude) * metresPerDegreeLatitude
            guard width > 0 || height > 0 else { return nil }
            scale = min((size.width - 2 * inset) / max(width, 1), (size.height - 2 * inset) / max(height, 1))
            origin = CGPoint(x: (size.width - width * scale) / 2, y: (size.height - height * scale) / 2)
            minLatitude = low.latitude
            minLongitude = low.longitude
        }

        func place(_ point: GeoPoint) -> CGPoint {
            let east = (point.longitude - minLongitude) * metresPerDegreeLongitude
            let north = (point.latitude - minLatitude) * 111_195.0
            return CGPoint(x: origin.x + east * scale, y: origin.y + (height - north) * scale)
        }
    }
}
