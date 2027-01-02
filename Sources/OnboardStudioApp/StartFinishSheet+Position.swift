import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Where a line is placed (#934): the map, the slider that has the dot, and the picture a clip has of the place. It
/// alone knows how these stand to each other. Without a clip to show there is the map with the slider under it.
struct StartFinishPlace: View {
    enum Arrangement { case underTheMap, besideTheMap }

    var arrangement = Arrangement.underTheMap
    let map: StartFinishMap
    let controls: PositionControls
    let picture: LinePicture
    /// How far a line-up under way has come, where that is known.
    let lineUp: Double?

    /// What the controls need beside it. Smaller than 180 × 101 it gives the map nothing more.
    private static let pictureSize = CGSize(width: 240, height: 135)

    var body: some View {
        if !picture.hasRoom {
            VStack(alignment: .leading, spacing: 8) {
                map
                controls
            }
        } else if arrangement == .underTheMap {
            VStack(alignment: .leading, spacing: 8) {
                map
                HStack(alignment: .top, spacing: 8) {
                    box
                    controls
                }
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                map
                VStack(alignment: .leading, spacing: 8) {
                    box
                    controls
                }
                .frame(width: Self.pictureSize.width)
            }
        }
    }

    private var box: some View {
        ClipPictureBox(picture: picture, lineUp: lineUp)
            .frame(width: Self.pictureSize.width, height: Self.pictureSize.height)
    }
}

/// The clip's picture of the place touched last, or why it has none. It takes no focus: the arrow keys and Space are
/// the map's.
struct ClipPictureBox: View {
    let picture: LinePicture
    let lineUp: Double?

    var body: some View {
        ZStack {
            if let shown = picture.picture {
                Image(shown.image, scale: 1, label: Text(shown.caption.label)).resizable().scaledToFit()
                    .opacity(picture.isLate ? 0.4 : 1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(shown.caption.label)
                    .accessibilityIdentifier("startFinish.picture")
                if picture.isLate { ring }
            } else if let missing = picture.missing {
                VStack(spacing: 6) {
                    PictureWords(words: missing.wordsInSheet).multilineTextAlignment(.center)
                    if missing == .liningUp {
                        ProgressView(value: lineUp).controlSize(.small).accessibilityLabel("Lining up the clip")
                    }
                }
                .padding(10)
            } else {
                ring
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var ring: some View {
        ProgressView().controlSize(.small).accessibilityLabel("Reading the clip's picture")
    }
}

/// What is said of the picture, or in place of it.
private struct PictureWords: View {
    let words: String

    var body: some View {
        Text(words).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words)
            .accessibilityIdentifier("startFinish.picture.words")
    }
}

/// The slider that moves the dot, what is placed at the dot, and what is said of the picture.
struct PositionControls: View {
    let editor: StartFinishEditor
    let trace: StartFinishTrace
    let preview: TimingPreview?
    @Binding var position: Double
    let stretch: ClosedRange<Double>
    let units: AppUnits
    let picture: LinePicture

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Alone under the map there is room for one row of them, but not with a second button.
            let layout =
                picture.hasRoom || editor.sectors.mode == .manual || editor.isInRuns
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                slider
                if picture.hasRoom {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons }
                        VStack(alignment: .leading, spacing: 6) { buttons }
                    }
                } else {
                    HStack(spacing: 8) { buttons }
                }
            }
            if let none = picture.clips?.whyNone {
                PictureWords(words: none.wordsInSheet)
            } else if let shown = picture.picture {
                PictureWords(words: shown.caption.words)
            }
            if picture.clips?.hasSeveralCameras == true { cameras }
        }
    }

    private var slider: some View {
        HStack(spacing: 8) {
            // Named by the modifier alone: with a label of its own as well, VoiceOver says both (#1025).
            Slider(value: $position, in: stretch)
                .help("Moves the dot along the drive")
                .accessibilityLabel("Position")
                .accessibilityValue(positionWords)
                .accessibilityIdentifier("startFinish.position")
            Text(positionWords).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 120, alignment: .leading)
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(editor.isInRuns ? "Place Start Here" : "Place Start/Finish Here") {
            if let line = trace.line(at: position) { editor.place(line) }
        }
        .help("Puts the line at the dot, across the way the car was going")
        .accessibilityIdentifier("startFinish.placeHere")
        if editor.isInRuns {
            Button("Place Finish Here") {
                if let line = trace.line(at: position) { editor.place(line, as: .finish) }
            }
            .help("Puts the finish at the dot, across the way the car was going")
            .accessibilityIdentifier("startFinish.placeFinishHere")
        }
        if editor.sectors.mode == .manual {
            Button("Add Gate Here") { editor.addGate(at: position, on: trace, preview: preview) }
                .disabled(!editor.canAddGate)
                .help("Puts a gate at the dot, across the way the car was going")
                .accessibilityIdentifier("startFinish.addGate")
        }
    }

    /// Those that have the moment, and the one chosen, whose picture may still be on its way.
    private var cameras: some View {
        let offered = picture.moment.flatMap { picture.clips?.offered(at: $0) } ?? []
        let shown = picture.moment.flatMap { picture.clips?.shown(at: $0) }
        return Picker("Picture from", selection: Binding(get: { shown?.id }, set: { picture.choose($0) })) {
            if offered.isEmpty { Text("None").tag(UUID?.none) }
            ForEach(offered) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .controlSize(.small)
        .disabled(offered.count < 2)
        .help("Two cameras ran at once here: which one's picture is shown")
        .accessibilityIdentifier("startFinish.picture.camera")
    }

    /// "0:42.30 · 143 km/h": into the lap or the drive, and how fast.
    private var positionWords: String {
        let time = TimeParsing.lapTimeString(max(0, position - stretch.lowerBound))
        let speed = trace.session[.speed]?.value(at: position).map { units.speed.text(metersPerSecond: $0) }
        return [time, speed].compactMap(\.self).joined(separator: " · ")
    }
}

// MARK: - Which place the picture is of

extension StartFinishSheet {
    /// The dot and the marks as they are, and what the gates are called.
    struct Marks: Equatable {
        var sheet: SheetMarks
        var numbers: [Int]
    }

    var marks: Marks? {
        guard let editor else { return nil }
        return Marks(
            sheet: SheetMarks(
                position: position, line: editor.line, finish: editor.mark(.finish), gates: editor.gates,
                selected: editor.selected),
            numbers: GateOrder(editor.gates, preview: preview).indices)
    }

    func follow(from old: Marks?, to new: Marks?) {
        guard let old, let new else { return }
        pictured = new.sheet.place(since: old.sheet, showing: pictured)
        showPlace()
    }

    /// Shows the place touched last, at the moment the car is there on the lap the slider goes along.
    private func showPlace() {
        guard picture.clips != nil, let editor, let trace else { return }
        guard case .mark(let mark) = pictured, let line = editor.mark(mark) else {
            return picture.show("the dot", at: position)
        }
        let name =
            switch mark {
            case .line: editor.isInRuns ? "the start" : "the start/finish line"
            case .finish: "the finish"
            case .gate(let index): "gate \(GateOrder(editor.gates, preview: preview).number(of: index))"
            }
        picture.show(
            name, at: LineMoment.time(at: line, in: trace.session, range: stretch, last: picture.moment))
    }

    /// Opens the session's clips and shows the place. What there is to show is settled before the sheet is there, so
    /// that nothing in it moves; but a disk that is asleep is waited for no longer than `patience`.
    func openClips(patience: Duration = .zero) async {
        let records = clips()
        guard !records.isEmpty, let trace else { return }
        let ids = Set(records.map(\.id))
        let lineUps = ClipLineUps.shared.states.filter { ids.contains($0.key) }.mapValues(\.state.standing)
        let found = ClipsOnDrive(
            records, of: entry, session: trace.session, stretch: stretch, isLap: isLapShown, lineUps: lineUps)
        Task {
            await picture.open(found, records)
            showPlace()
        }
        let limit = ContinuousClock.now + patience
        repeat {
            try? await Task.sleep(for: .milliseconds(10))
        } while picture.isOpening && ContinuousClock.now < limit && !Task.isCancelled
    }

    /// How far the line-up of one of its clips has come.
    var lineUpProgress: Double? {
        guard case .working(let progress) = ClipLineUps.shared.state(ofSession: entry.id) else { return nil }
        return progress
    }
}
