import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Which circuit and configuration to show the edges of, and the sessions whose laps they are shown along and measured
/// from.
struct TrackEdgesRequest: Identifiable {
    let id = UUID()
    /// `LogbookFilter.circuitKey`: the circuit and its configuration (#549).
    let key: String
    let title: String
    let sessions: EdgeMeasurementPlan.Sessions
    let circuit: Circuit

    /// The session whose best lap is drawn.
    var entry: LogbookEntry { sessions.reference }
}

/// A circuit's edges on its aerial photo (#918), to look at where the measuring was not sure and to put right.
///
/// The edges are measured with nobody asking, so most people open this to check: the stretches to check are
/// counted, and Previous and Next go to each. Only a photo from an `AerialPhotoSource`, whose licence allows it,
/// is ever shown here, or where there is none a satellite picture on the driver's own account (#942): this sheet is
/// all that holds that one, and it goes when the sheet does.
struct TrackEdgesSheet: View {
    let request: TrackEdgesRequest
    /// The session's file, read off the main thread; `nil` when it cannot be found or read.
    let load: () async -> TelemetrySession?
    /// The laps of every session that says where the car went, for measuring the edges; `nil` when they cannot be read.
    let loadLaps: () async -> EdgeMeasurement.Laps?
    /// Measures the edges and keeps them, when they would be measured by themselves in a moment.
    let measureIfDue: () async -> Void
    /// Asks for the circuit's photo and says what went wrong.
    let getPhoto: () async -> String?
    /// Asks for a satellite picture to measure on, where there is no photo to be had. It is this sheet's alone.
    let getPicture: () async throws -> AerialPhoto
    /// Keeps what was measured on that picture, or why nothing could be, as is done with a photo's by itself.
    let keepMeasured: (Result<TrackEdges, EdgeMeasurement.Refusal>) -> Void
    /// The edges to keep for the circuit, or `nil` for none, given on Done when they have changed.
    let save: (TrackEdges?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager

    @State private var phase = Phase.reading
    @State private var editor: TrackEdgeEditor?
    /// The lap and the photo, for Measure Again.
    @State private var ground: EdgeGround?
    /// The lap, while there is no photo to lay it on.
    @State private var laps: EdgeMeasurement.Laps?
    /// Why the photo gave no edges, when it gave none.
    @State private var refusal: EdgeMeasurement.Refusal?
    /// Why Measure Again changed nothing, or why there is no satellite picture.
    @State private var problem: String?
    @State private var isMeasuring = false
    @State private var measuring: Task<Void, Never>?
    /// A satellite picture is being asked for, or measured.
    @State private var picturing: Task<Void, Never>?
    @State private var isAskingToMeasure = false
    @State private var zoom = 1.0
    @State private var shown: TrackEdgeMap.Shown?
    @FocusState private var mapFocused: Bool
    var units = AppUnits()

    enum Phase { case reading, measuring, unreadable, noLap, noPhoto, ready }

    /// As much as lets the sheet fit a Logbook at its default 1000 × 620 under its toolbar, with two lines on
    /// how to go about it, three on why the photo gave none and two rows of buttons.
    static let contentHeight: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Track Edges").font(.title2)
            Text(explanation).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            content
            HStack {
                if phase == .ready, let editor { edgeButtons(editor) }
                Spacer()
                Button("Cancel", role: .cancel) {
                    editor?.close()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("edges.cancel")
                Button("Done", action: commit).keyboardShortcut(.defaultAction)
                    .disabled(phase != .ready || isMeasuring)
                    .accessibilityIdentifier("edges.done")
            }
        }
        .padding(20)
        .frame(width: 860)
        .task { await read() }
        // However it goes: what is still measuring must not change edges nobody is looking at any more.
        .onDisappear {
            measuring?.cancel()
            picturing?.cancel()
            editor?.close()
            // A satellite picture is held for no longer than this is open.
            ground = nil
        }
        // Somebody else may have been getting the photo: it is shown when it comes.
        .onChange(of: AerialPhotos.shared.records[request.circuit.id]?.picture) {
            if phase == .noPhoto { Task { await read() } }
        }
    }

    private var explanation: String {
        // Nothing to drag, and nothing to say how to.
        if [.unreadable, .noLap, .noPhoto].contains(phase) { return "Where the track ends at \(request.title)." }
        let when = request.entry.date.map { " on \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""
        // The lap drawn is then not the best the circuit's card names.
        let leavingOut = request.sessions.leaveOutTheBest ? ", not counting sessions whose GPS is poor" : ""
        return "\(request.title) from above, with your best lap here\(when)\(leavingOut). "
            + "Drag an edge to where the tarmac ends, and the edge near it follows. From the keyboard, the left and "
            + "right arrow keys go along the edge, and the up and down ones move it out and in, further with Shift."
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading:
            ProgressView("Reading the lap…").frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .measuring:
            ProgressView("Measuring the edges on the photo…")
                .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .unreadable:
            ContentUnavailableView(
                "The Lap Cannot Be Read", systemImage: "doc.questionmark",
                description: Text(
                    "The file of the session with your best lap here is not where the logbook has it. Find it, or "
                        + "add the session again, to see the edges along its lap.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .noLap:
            ContentUnavailableView(
                "No Lap to Draw", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                description: Text(
                    "The session with your best lap here has no GPS trace of a complete lap to show the edges along.")
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .noPhoto:
            TrackEdgesPhotoOffer(
                circuit: request.circuit, get: getPhoto, getPicture: askForPicture,
                isGettingPicture: picturing != nil, pictureProblem: problem
            )
            .frame(maxWidth: .infinity, minHeight: Self.contentHeight)
        case .ready:
            if let editor, let ground { ready(editor, on: ground) }
        }
    }

    // MARK: - The map and what is under it

    private func ready(_ editor: TrackEdgeEditor, on ground: EdgeGround) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let notice = notice(editor) {
                Text(notice).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("edges.notice")
            }
            TrackEdgeMap(
                editor: editor, photo: ground.photo, unit: units.coaching.distance, zoom: $zoom, shown: shown,
                isFocused: $mapFocused
            )
            .frame(height: Self.contentHeight)
            .overlay(alignment: .topLeading) {
                if let spot = editor.selected {
                    caption(Text(editor.words(for: spot, in: units.coaching.distance)))
                        .accessibilityIdentifier("edges.selection")
                }
            }
            .overlay(alignment: .bottom) {
                // Beside each other, so that a long credit takes two lines and is not under the legend.
                HStack(alignment: .bottom, spacing: 0) {
                    if let company = ground.company {
                        caption(SatelliteCredit(company: company, standing: standing(of: editor)), takesClicks: true)
                    } else {
                        caption(
                            Text(source(editor, credit: ground.photo.record.credit))
                                .fixedSize(horizontal: false, vertical: true)
                        )
                        .accessibilityIdentifier("edges.source")
                    }
                    Spacer(minLength: 0)
                    caption(EdgeLegend(editor: editor).fixedSize())
                }
            }
            .background { if ground.company != nil { NoWindowSnapshot() } }
            .disabled(isMeasuring)
            // After that, which would dim it.
            .overlay(alignment: .topTrailing) { if let company = ground.company { SatelliteLogo(company: company) } }
            checkingRow(editor)
        }
    }

    private func caption(_ content: some View, takesClicks: Bool = false) -> some View {
        content.font(.caption)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
            .padding(6)
            .allowsHitTesting(takesClicks)
    }

    private func checkingRow(_ editor: TrackEdgeEditor) -> some View {
        let stretches = editor.stretches.count
        return HStack {
            Text(CircuitEdgesLine.toCheck(editor.result()))
                .accessibilityIdentifier("edges.count")
            Button("Previous", systemImage: "chevron.left") { go(editor, forward: false) }
                .disabled(stretches == 0)
                .help("Shows the stretch to check before this one, or one that is not measured")
                .accessibilityLabel("Previous Stretch")
                .accessibilityIdentifier("edges.previous")
            Button("Next", systemImage: "chevron.right") { go(editor, forward: true) }
                .disabled(stretches == 0)
                .help("Shows the next stretch to check, or one that is not measured")
                .accessibilityLabel("Next Stretch")
                .accessibilityIdentifier("edges.next")
            Button("Looks Right", systemImage: "checkmark") {
                editor.confirmSelectedStretch()
                mapFocused = true
            }
            .disabled(editor.stretch(at: editor.selected) == nil)
            .help("Keeps the edge of the stretch selected as it is drawn")
            .accessibilityIdentifier("edges.looksRight")
            Spacer()
            Picker("Edge", selection: side(of: editor)) {
                Text("Left Edge").tag(TrackEdges.Side?.some(.left))
                Text("Right Edge").tag(TrackEdges.Side?.some(.right))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("The edge the arrow keys move")
            .accessibilityLabel("Edge")
            .accessibilityIdentifier("edges.side")
        }
        .disabled(isMeasuring)
    }

    /// The edge the keyboard is on. Choosing the other goes across the track to it.
    private func side(of editor: TrackEdgeEditor) -> Binding<TrackEdges.Side?> {
        Binding(
            get: { editor.selected?.side },
            set: { side in
                guard let side, side != editor.selected?.side else { return }
                editor.selected = .init(side: side, station: editor.selected?.station ?? 0)
                mapFocused = true
            })
    }

    @ViewBuilder private func edgeButtons(_ editor: TrackEdgeEditor) -> some View {
        Button("Measure Again") {
            if editor.isAdjustedByHand { isAskingToMeasure = true } else { measureAgain() }
        }
        .disabled(isMeasuring)
        .help("Reads the edges off the photo once more, along the lap drawn on it")
        .accessibilityIdentifier("edges.measure")
        .confirmationDialog("Measure the edges again?", isPresented: $isAskingToMeasure) {
            Button("Measure Again", action: measureAgain)
        } message: {
            Text("What you put right by hand is replaced by what the photo shows. Edit ▸ Undo brings it back.")
        }
        Button("Remove Edges") {
            problem = nil
            editor.removeEdges()
        }
        .disabled(isMeasuring || !editor.hasEdges)
        .help("Takes the edges off the circuit, so Replay draws the road as it estimates it")
        .accessibilityIdentifier("edges.remove")
        if isMeasuring {
            ProgressView().controlSize(.small).accessibilityLabel("Measuring the edges on the photo")
        }
    }

    /// What there is to say of edges that are only an estimate, or that could not be measured again.
    private func notice(_ editor: TrackEdgeEditor) -> String? {
        if let problem { return problem }
        guard !editor.hasEdges else { return nil }
        let why = refusal?.explanation ?? "No edges are kept for this circuit."
        return why + " What is drawn is Replay's estimate of the road: drag it to where the tarmac ends, and the "
            + "parts you drag are kept."
    }

    private func source(_ editor: TrackEdgeEditor, credit: String) -> String {
        ["Photo: \(credit)", standing(of: editor)].compactMap(\.self).joined(separator: " · ")
    }

    private func standing(of editor: TrackEdgeEditor) -> String? {
        guard editor.hasEdges else { return nil }
        return editor.isAdjustedByHand ? "Edges adjusted by hand" : "Edges as measured"
    }

    private func go(_ editor: TrackEdgeEditor, forward: Bool) {
        editor.selectStretch(forward: forward)
        guard let spot = editor.selected, let stretch = editor.stretch(at: spot) else { return }
        shown = .init(station: spot.station, metres: Double(stretch.count) * editor.line.step)
        mapFocused = true
    }

}

// MARK: - Reading, measuring and keeping

extension TrackEdgesSheet {
    private func read() async {
        phase = .reading
        guard let session = await load() else {
            phase = .unreadable
            return
        }
        let (key, circuit) = (request.key, request.circuit.id)
        guard let laps = await Task.detached(operation: { EdgeMeasurement.Laps(of: session) }).value else {
            phase = .noLap
            return
        }
        self.laps = laps
        let store = AerialPhotoStore.app
        guard let photo = await Task.detached(operation: { store.photo(for: circuit) }).value else {
            phase = .noPhoto
            return
        }
        if TrackLibrary.app.definition(id: key)?.edges == nil {
            phase = .measuring
            await measureIfDue()
        }
        await show(EdgeGround(photo: photo, laps: laps))
    }

    private func askForPicture() {
        guard picturing == nil else { return }
        problem = nil
        picturing = Task {
            problem = await showPicture()
            picturing = nil
        }
    }

    /// Asks for a satellite picture and shows the edges on it, measured there when there were none: why there is
    /// none, or `nil`.
    private func showPicture() async -> String? {
        guard let laps else { return nil }
        let photo: AerialPhoto
        do {
            photo = try await getPicture()
        } catch let none as LogbookModel.NoPicture {
            return none.words
        } catch {
            return nil
        }
        // The sheet may have gone, or an open photo have come, while it was on its way.
        guard !Task.isCancelled, phase == .noPhoto else { return nil }
        let ground = EdgeGround(photo: photo, laps: laps)
        if TrackLibrary.app.definition(id: request.key)?.edges == nil {
            phase = .measuring
            let from = await loadLaps() ?? laps
            let found = await Task.detached(priority: .userInitiated) { ground.measured(from: from).map(\.edges) }.value
            guard !Task.isCancelled else { return nil }
            keepMeasured(found)
        }
        await show(ground)
        return nil
    }

    private func show(_ ground: EdgeGround) async {
        let key = request.key
        let kept = TrackLibrary.app.definition(id: key)?.edges
        refusal = kept == nil ? AerialPhotoStore.app.edgeNotes()?[key]?.refusal : nil
        let read = await Task.detached { (estimate: ground.offsets(of: nil), kept: ground.offsets(of: kept)) }.value
        guard let estimate = read.estimate, let offsets = read.kept else {
            phase = .noLap
            return
        }
        let editor = TrackEdgeEditor(
            kept: kept, offsets: offsets, estimate: estimate, photo: ground.photo.record.credit)
        editor.undoManager = undoManager
        self.ground = ground
        self.editor = editor
        phase = .ready
        mapFocused = true
    }

    private func measureAgain() {
        guard !isMeasuring else { return }
        isMeasuring = true
        problem = nil
        measuring = Task {
            await measureOnceMore()
            isMeasuring = false
        }
    }

    private func measureOnceMore() async {
        guard let editor, let ground else { return }
        let from = await loadLaps() ?? ground.laps
        let result = await Task.detached(priority: .userInitiated) { ground.measured(from: from) }.value
        guard !Task.isCancelled, !editor.isClosed else { return }
        switch result {
        case .success(let found): editor.replace(with: found.edges, offsets: found.offsets)
        case .failure(let refusal):
            self.refusal = refusal
            // With no edges, the notice says why by itself.
            problem = editor.hasEdges ? refusal.explanation + " The edges are as they were." : nil
        }
    }

    private func commit() {
        guard let editor else { return }
        let (hasChanged, result) = (editor.hasChanged, editor.result())
        editor.close()
        if hasChanged { save(result) }
        dismiss()
    }
}

/// A circuit's photo and the laps its edges are read along, of the session whose best is drawn.
nonisolated struct EdgeGround: Sendable {
    let photo: AerialPhoto
    let laps: EdgeMeasurement.Laps

    /// Whose satellite picture it is, when it is one and no open photo.
    var company: AerialPhotoSource.MeasuringOnly? { AerialPhotoSource.named(photo.record.source)?.measuringOnly }

    /// `edges` along the best lap; the road's estimate for `nil`.
    func offsets(of edges: TrackEdges?) -> EdgeOffsets? {
        EdgeOffsets.read(edges, reference: laps.reference, laps: laps.all)
    }

    /// The edges measured `from` the laps of every session that counts.
    func measured(
        from laps: EdgeMeasurement.Laps
    ) -> Result<(edges: TrackEdges, offsets: EdgeOffsets), EdgeMeasurement.Refusal> {
        EdgeMeasurement.measure(photo, along: laps).flatMap { edges in
            guard let offsets = offsets(of: edges) else { return .failure(.noLap) }
            return .success((edges, offsets))
        }
    }
}

/// What the lines on the map are, as they are drawn there: only those that are.
private struct EdgeLegend: View {
    let editor: TrackEdgeEditor

    var body: some View {
        let standings = Set((editor.offsets.left + editor.offsets.right).map { EdgeStroke($0.standing) })
        HStack(spacing: 10) {
            ForEach(EdgeStroke.allCases.filter { $0 == .lap || standings.contains($0) }, id: \.self) { stroke in
                HStack(spacing: 4) {
                    Canvas { context, size in
                        var line = Path()
                        line.move(to: CGPoint(x: 2, y: size.height / 2))
                        line.addLine(to: CGPoint(x: size.width - 2, y: size.height / 2))
                        context.stroke(line, with: .color(.black.opacity(0.55)), style: stroke.style(widerBy: 2))
                        context.stroke(line, with: .color(stroke.colour), style: stroke.style(widerBy: 0))
                    }
                    .frame(width: 30, height: 10)
                    .accessibilityHidden(true)
                    Text(stroke.title)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("edges.legend")
    }
}
