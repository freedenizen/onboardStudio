import Foundation
import Observation
import TelemetryKit

/// What Track Edges… edits (#918): where a circuit's tarmac ends, as metres to either side of its best
/// lap's line, which the driver can put right where the measuring was unsure or wrong.
///
/// Each change is a step of the sheet's Undo. Cancel and Done take those steps away again, and Done is one
/// step of the Logbook's Undo, Edit Track Edges.
@MainActor @Observable
public final class TrackEdgeEditor {
    /// A place on an edge: the one the keyboard moves.
    public struct Spot: Equatable, Sendable {
        public var side: TrackEdges.Side
        public var station: Int

        public init(side: TrackEdges.Side, station: Int) {
            self.side = side
            self.station = station
        }
    }

    /// A run of places somebody should look at: measured without being sure, or not measured at all.
    public struct Stretch: Equatable, Sendable {
        public var side: TrackEdges.Side
        public var first: Int
        public var count: Int
        public var standing: EdgeOffsets.Standing
    }

    /// Everything a step of Undo puts back.
    private struct State: Equatable {
        var offsets: EdgeOffsets
        var source: TrackEdges.Source?
        var isByHand: Bool
        var measured: Date
    }

    /// How far each way along the track a drag takes the edge with it.
    public static let falloffMeters = 24.0
    /// Where an edge can be put: a little across the line, which a GPS can be off by, and no further out
    /// than Replay looks for one.
    public static let range = -10.0...40.0
    /// The two edges are never nearer each other than this.
    public static let narrowestRoad = 2.0
    /// What the arrow keys move an edge by, and with Shift.
    public static let nudgeMeters = 0.25
    public static let largeNudgeMeters = 1.0

    /// The edges as the circuit has them, `nil` for none.
    private let kept: TrackEdges?
    private let opened: State
    /// Replay's own guess at the road, which is what is left when the edges are removed.
    private let estimate: EdgeOffsets
    /// What edges drawn with none to begin from say they were drawn over.
    private let photo: String?

    private var state: State
    public var offsets: EdgeOffsets { state.offsets }
    public var line: EdgeLine { state.offsets.line }
    /// Whether anybody has moved or confirmed them since they were measured.
    public var isAdjustedByHand: Bool { state.isByHand }

    public var selected: Spot?

    /// The sheet's undo manager, set by the sheet when it appears.
    @ObservationIgnored public weak var undoManager: UndoManager?

    /// The editor for `kept`, the circuit's edges, read along a lap as `offsets`; with none kept both are the
    /// road's `estimate`. `photo` is the credit of the picture they are looked at on.
    public init(kept: TrackEdges?, offsets: EdgeOffsets, estimate: EdgeOffsets, photo: String?) {
        self.kept = kept
        self.estimate = estimate
        self.photo = photo
        opened = State(
            offsets: offsets, source: kept?.source, isByHand: kept?.adjustedByHand ?? false,
            measured: kept?.measured ?? Date())
        state = opened
    }

    // MARK: - What Done keeps

    /// Whether Done has anything to do.
    public var hasChanged: Bool { state != opened }

    /// Whether there is an edge to keep, or to remove.
    public var hasEdges: Bool { state.source != nil }

    /// The edges to keep for the circuit; `nil` when they were removed or there never were any. The very ones
    /// it has when nothing was changed.
    public func result() -> TrackEdges? {
        guard hasChanged else { return kept }
        guard let source = state.source else { return nil }
        return state.offsets.edges(source: source, adjustedByHand: state.isByHand, measured: state.measured)
    }

    // MARK: - Reading

    /// Metres into the lap of a station.
    public func distance(of station: Int) -> Double { Double(station) * line.step }

    public func offset(at spot: Spot) -> Double { state.offsets[spot.side][spot.station].offset }

    public func standing(at spot: Spot) -> EdgeOffsets.Standing { state.offsets[spot.side][spot.station].standing }

    /// The stretches to look at, and those with no edge, in the order the lap meets them.
    public var stretches: [Stretch] {
        [TrackEdges.Side.left, .right].flatMap { side in
            line.runs { state.offsets[side][$0].standing == .uncertain }
                .map { Stretch(side: side, first: $0.first, count: $0.count, standing: .uncertain) }
                + state.offsets.gaps(side)
                .map { Stretch(side: side, first: $0.first, count: $0.count, standing: .estimated) }
        }
        .sorted { ($0.first, $0.side == .left ? 0 : 1) < ($1.first, $1.side == .left ? 0 : 1) }
    }

    /// The stretch to look at that `spot` is on.
    public func stretch(at spot: Spot?) -> Stretch? {
        guard let spot else { return nil }
        return stretches.first { $0.side == spot.side && contains($0, spot.station) }
    }

    private func contains(_ stretch: Stretch, _ station: Int) -> Bool {
        (station - stretch.first + line.count) % line.count < stretch.count
    }

    private func middle(of stretch: Stretch) -> Spot {
        Spot(side: stretch.side, station: (stretch.first + stretch.count / 2) % line.count)
    }

    // MARK: - Going to a place

    /// Selects the middle of the next stretch to look at, or of the one before, round the lap from the place
    /// selected.
    public func selectStretch(forward: Bool) {
        let all = stretches
        guard !all.isEmpty else { return }
        if let selected, let now = all.firstIndex(where: { $0.side == selected.side && contains($0, selected.station) })
        {
            self.selected = middle(of: all[(now + (forward ? 1 : all.count - 1)) % all.count])
            return
        }
        let from = selected?.station ?? 0
        let next = forward ? all.first { $0.first >= from } : all.last { $0.first < from }
        self.selected = (next ?? (forward ? all.first : all.last)).map(middle(of:))
    }

    /// Moves the selection along its edge; to the first place on the left edge when there is none.
    public func step(by stations: Int) {
        guard let spot = selected else {
            selected = Spot(side: .left, station: 0)
            return
        }
        if let station = line.station(spot.station, movedBy: stations) {
            selected = Spot(side: spot.side, station: station)
        }
    }

    /// Selects the place opposite, on the other edge.
    public func selectOtherSide() {
        guard let spot = selected else {
            selected = Spot(side: .right, station: 0)
            return
        }
        selected = Spot(side: spot.side == .left ? .right : .left, station: spot.station)
    }

    // MARK: - Changing the edges, each undoable

    /// Moves the selected place `metres` away from the line, or towards it for a negative figure, as one step
    /// of Undo: Move Edge.
    public func nudgeSelected(by metres: Double) {
        guard let spot = selected else { return }
        change("Move Edge") { move(spot, to: offset(at: spot) + metres, from: $0) }
    }

    /// The edges as they were when a drag began.
    @ObservationIgnored private var dragStart: State?

    /// A drag begins at the edges as they are now. One that never ended, because the pointer was taken from it,
    /// ends here and is a step of Undo of its own.
    public func beginDrag() {
        endDrag()
        dragStart = isClosed ? nil : state
    }

    /// Moves the edge at `spot` to `offset` metres from the line while it is dragged, and what is near it
    /// along the track with it, less and less; `endDrag()` makes the drag one step of Undo.
    public func drag(_ spot: Spot, to offset: Double) {
        guard !isClosed else { return }
        let start = dragStart ?? state
        dragStart = start
        selected = spot
        state = start
        move(spot, to: offset, from: start)
    }

    public func endDrag() {
        guard let start = dragStart else { return }
        dragStart = nil
        guard start != state else { return }
        registerUndo(back: start, name: "Move Edge")
    }

    /// Says that the stretch the selected place is on is right as it stands, as one step of Undo: Confirm Edge.
    public func confirmSelectedStretch() {
        guard let stretch = stretch(at: selected) else { return }
        change("Confirm Edge") { _ in
            for turn in 0..<stretch.count {
                state.offsets[stretch.side][(stretch.first + turn) % line.count].standing = .known
            }
            markByHand()
        }
    }

    /// Puts `edges`, measured afresh and read along the same lap as `offsets`, in the place of what is there,
    /// as one step of Undo: Measure Again.
    public func replace(with edges: TrackEdges, offsets: EdgeOffsets) {
        change("Measure Again") { _ in
            state = State(
                offsets: offsets, source: edges.source, isByHand: edges.adjustedByHand, measured: edges.measured)
        }
    }

    /// Takes the edges away, which leaves Replay its own estimate, as one step of Undo: Remove Edges.
    public func removeEdges() {
        change("Remove Edges") { _ in
            state = State(offsets: estimate, source: nil, isByHand: false, measured: state.measured)
        }
    }

    /// Moves one place and, by a smooth share, those within `falloffMeters` of it, all from where `start` has
    /// them, so that a drag there and back leaves nothing behind.
    private func move(_ spot: Spot, to offset: Double, from start: State) {
        let places = start.offsets[spot.side]
        let other = start.offsets[spot.side == .left ? .right : .left]
        guard places.indices.contains(spot.station), offset.isFinite else { return }
        func held(_ offset: Double, at station: Int) -> Double {
            let least = max(Self.range.lowerBound, Self.narrowestRoad - other[station].offset)
            return min(max(offset, least), max(Self.range.upperBound, least))
        }
        let by = held(offset, at: spot.station) - places[spot.station].offset
        guard by != 0 else { return }
        // Never round a short loop to the same place twice.
        let reach = min(Int((Self.falloffMeters / line.step).rounded(.up)) - 1, (line.count - 1) / 2)
        for away in -max(reach, 0)...max(reach, 0) {
            guard let station = line.station(spot.station, movedBy: away) else { continue }
            let share = (1 + cos(.pi * Double(away) * line.step / Self.falloffMeters)) / 2
            state.offsets[spot.side][station].offset = held(places[station].offset + by * share, at: station)
            // An edge drawn where there was none is known as far as it was drawn.
            if places[station].standing == .estimated { state.offsets[spot.side][station].standing = .known }
        }
        // Somebody has looked at the whole of a stretch they have put right.
        if let doubt = line.runs(where: { places[$0].standing == .uncertain }).first(where: { run in
            (spot.station - run.first + line.count) % line.count < run.count
        }) {
            for turn in 0..<doubt.count {
                state.offsets[spot.side][(doubt.first + turn) % line.count].standing = .known
            }
        }
        markByHand()
    }

    private func markByHand() {
        state.isByHand = true
        if state.source == nil {
            state.source = TrackEdges.Source(kind: .drawn, detail: photo)
            state.measured = Date()
        }
        nameCompany()
    }

    /// Edges that came from elsewhere and are put right over a company's satellite picture are its as well from then on
    /// (#942): its credit goes with them, and they are not handed on.
    private func nameCompany() {
        guard let photo, var source = state.source, let company = AerialPhotoSource.companies(namedIn: photo).first,
            !AerialPhotoSource.companies(namedIn: source.detail).contains(company)
        else { return }
        source.detail = [source.detail, "adjusted over \(photo)"].compactMap(\.self).joined(separator: "; ")
        state.source = source
    }

    // MARK: - Undo

    private func change(_ name: String, _ body: (State) -> Void) {
        guard !isClosed else { return }
        endDrag()
        let before = state
        body(before)
        guard state != before else { return }
        registerUndo(back: before, name: name)
    }

    private func registerUndo(back to: State, name: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                let now = editor.state
                editor.dragStart = nil
                editor.state = to
                editor.registerUndo(back: now, name: name)
            }
        }
        undoManager.setActionName(name)
    }

    /// Whether the sheet has gone. Nothing changes the edges after that: a measuring that was still running has
    /// nobody left to show its result to, and a step of Undo for it would be one of an editor that is gone.
    @ObservationIgnored public private(set) var isClosed = false

    /// Takes the sheet's steps off the Undo stack for good: on Cancel and on Done, after which the Logbook has
    /// its one step, Edit Track Edges.
    public func close() {
        isClosed = true
        dragStart = nil
        undoManager?.removeAllActions(withTarget: self)
    }
}
