import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

extension EditorModel {
    /// Project ▸ Compare Laps… (#154).
    /// `range` narrows the export range (and where the playhead goes) to part of the lap — one
    /// corner, from the Coaching window (#322); by default it is the whole lap.
    func compareLaps(_ settings: LapComparisonSettings, range: ClosedRange<Double>? = nil) {
        let lapRange = projectRange(ofLap: settings.lap.lap, in: settings.lap.dataInputID)
        let range = range ?? lapRange
        edit("Compare Laps") { $0.compareLaps(settings, lapRange: range) }
        selectedObjectID = nil
        selectedSegmentID = nil
        guard let range else { return }
        // The whole lap opens on its first frame inside the lap, not the frame that holds its
        // start, which began in the lap before (#870).
        if range == lapRange, let start = firstFrame(ofLap: settings.lap.lap, in: settings.lap.dataInputID) {
            seek(to: start)
        } else {
            seek(to: range.lowerBound)
        }
    }

    /// Project ▸ Stop Comparing Laps.
    func stopComparingLaps() {
        let before = project
        edit("Stop Comparing Laps") { $0.stopComparingLaps() }
        selectedObjectID = nil
        guard project != before else { return }
        leaveNote(
            "Stopped comparing laps: the compared lap is gone and this layout stays; undo past Compare Laps, "
                + "or apply a template, to bring back the objects you had before.")
    }

    /// Puts `note` in the status line as the words of the edit just made: undoing the edit takes
    /// the note away, if it is still there, and redoing it puts it back (#870). Call it right after
    /// the edit, so its step and the note's share one group in Undo.
    func leaveNote(_ note: String) {
        statusMessage = note
        undoManager?.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                if editor.statusMessage == note { editor.statusMessage = nil }
                editor.undoManager?.registerUndo(withTarget: editor) { editor in
                    MainActor.assumeIsolated { editor.leaveNote(note) }
                }
            }
        }
    }

    /// The project time of the first frame inside `lap` of a data input: the frame a seek to
    /// the lap's start shows began in the lap before (#870).
    func firstFrame(ofLap number: Int, in dataInputID: InputID) -> Double? {
        guard let input = project.input(dataInputID),
            let lap = sessions[dataInputID]?.laps.first(where: { $0.number == number })
        else { return nil }
        return input.sync.firstFrame(reaching: lap.start, frameRate: project.settings.frameRate)
    }

    /// The complete, timed laps of a data input, for choosing one to compare.
    func comparableLaps(in dataInputID: InputID) -> [Lap] {
        (sessions[dataInputID]?.laps ?? []).filter { $0.isComplete && $0.duration != nil }
    }

    /// Where `lap` of a data input plays, in project seconds.
    func projectRange(ofLap number: Int, in dataInputID: InputID) -> ClosedRange<Double>? {
        guard let input = project.input(dataInputID),
            let lap = sessions[dataInputID]?.laps.first(where: { $0.number == number }), let end = lap.end
        else { return nil }
        let start = input.sync.projectTime(forInputTime: lap.start)
        let finish = input.sync.projectTime(forInputTime: end)
        return finish > start ? start...finish : nil
    }

    /// The camera that filmed a data input: the video it shares a clock with — embedded telemetry
    /// and a sidecar log follow their video — else the video in the same place in the list.
    func camera(for dataInputID: InputID) -> InputID? { project.camera(for: dataInputID) }
}

/// Project ▸ Compare Laps… (#154): which lap to play, which to compare it with, and how the two
/// pictures share the frame. The compared lap is kept level with the other by distance.
struct CompareLapsSheet: View {
    @Bindable var editor: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var lapData: InputID?
    @State private var lap: Int?
    @State private var lapVideo: InputID?
    @State private var comparedData: InputID?
    @State private var comparedLap: Int?
    @State private var comparedVideo: InputID?
    /// The compared side as a spliced lap (#328) rather than one of its laps.
    @State private var comparedSplice: LapComparisonSettings.ComparedSplice?
    @State private var layout = LapComparisonLayout.sideBySide

    /// What the compared side's lap picker offers: a lap, or a spliced lap of the same data.
    enum ComparedChoice: Hashable {
        case lap(Int)
        case splice(LapComparisonSettings.ComparedSplice)
    }

    var settings: LapComparisonSettings? {
        guard let lapData, let lap, let lapVideo, let comparedData, let comparedVideo else { return nil }
        // A spliced side needs a lap number only as a placeholder: the lap playing will do.
        guard let comparedLap = comparedLap ?? (comparedSplice != nil ? lap : nil) else { return nil }
        let first = LapComparisonSettings.Side(dataInputID: lapData, videoInputID: lapVideo, lap: lap)
        let second = LapComparisonSettings.Side(
            dataInputID: comparedData, videoInputID: comparedVideo, lap: comparedLap)
        if first == second, comparedSplice == nil { return nil }
        return LapComparisonSettings(lap: first, comparedLap: second, layout: layout, comparedSplice: comparedSplice)
    }

    var comparedChoice: Binding<ComparedChoice?> {
        Binding(
            get: {
                if let comparedSplice { return .splice(comparedSplice) }
                return comparedLap.map { .lap($0) }
            },
            set: { choice in
                switch choice {
                case .lap(let number):
                    comparedLap = number
                    comparedSplice = nil
                case .splice(let splice):
                    comparedSplice = splice
                case nil:
                    comparedLap = nil
                    comparedSplice = nil
                }
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Compare Laps").font(.title2)
            Text(
                "The lap plays as usual; the compared lap plays beside it, slowed down or sped up so it is always "
                    + "at the same point round the track. The delta between them shows beneath."
            )
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                Section("Lap") {
                    side(data: $lapData, lap: $lap, video: $lapVideo, identifier: "compare.lap")
                }
                Section("Compared with") {
                    side(
                        data: $comparedData, lap: $comparedLap, video: $comparedVideo,
                        identifier: "compare.comparedLap", choice: comparedChoice)
                }
                Picker("Layout", selection: $layout) {
                    ForEach(LapComparisonLayout.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .formStyle(.grouped)
            if settings == nil, lap != nil, comparedLap != nil, comparedSplice == nil {
                Label("Choose two different laps.", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if comparedSplice != nil {
                Text(
                    "A spliced lap's picture is cut from the laps it came from, so it jumps at each join; its "
                        + "readouts show the lap it is in at that moment."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            Text(
                "Replaces the objects in this project with the comparison layout; Undo puts them back. "
                    + "Stop Comparing Laps, later, removes the compared lap and keeps this layout: the objects "
                    + "from before come back only with Undo or a template."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Compare") {
                    guard let settings else { return }
                    editor.compareLaps(settings)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(settings == nil)
                .accessibilityIdentifier("compare.ok")
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear(perform: chooseDefaults)
    }

    /// A data input (when there is more than one), one of its laps, and its camera (likewise).
    /// `choice`, for the compared side, offers the spliced laps as well (#328).
    @ViewBuilder
    func side(
        data: Binding<InputID?>, lap: Binding<Int?>, video: Binding<InputID?>, identifier: String,
        choice: Binding<ComparedChoice?>? = nil
    ) -> some View {
        let dataInputs = editor.project.dataInputs
        if dataInputs.count > 1 {
            Picker("Data", selection: data) {
                ForEach(dataInputs) { Text($0.label).tag(Optional($0.id)) }
            }
            .onChange(of: data.wrappedValue) { _, id in
                guard let id else { return }
                lap.wrappedValue = bestLap(in: id)
                video.wrappedValue = editor.camera(for: id)
            }
        }
        let laps = data.wrappedValue.map(editor.comparableLaps) ?? []
        if let choice {
            Picker(laps.noun, selection: choice) {
                ForEach(laps, id: \.number) { lap in
                    Text("\(lap.title) — \(TimeParsing.lapTimeString(lap.duration ?? 0, decimals: 2))")
                        .monospacedDigit().tag(Optional(ComparedChoice.lap(lap.number)))
                }
                if laps.count > 1 {
                    Divider()
                    ForEach(LapComparisonSettings.ComparedSplice.allCases, id: \.self) { splice in
                        Text(splice.displayName).tag(Optional(ComparedChoice.splice(splice)))
                    }
                }
            }
            .accessibilityIdentifier(identifier)
        } else {
            Picker(laps.noun, selection: lap) {
                ForEach(laps, id: \.number) { lap in
                    Text("\(lap.title) — \(TimeParsing.lapTimeString(lap.duration ?? 0, decimals: 2))")
                        .monospacedDigit().tag(Optional(lap.number))
                }
            }
            .accessibilityIdentifier(identifier)
        }
        if laps.isEmpty {
            Text("This data has no complete laps or runs.").font(.caption).foregroundStyle(.secondary)
        }
        let videos = editor.project.videoInputs
        if videos.count > 1 {
            Picker("Camera", selection: video) {
                ForEach(videos) { Text($0.label).tag(Optional($0.id)) }
            }
        }
    }

    /// The session's best lap against the next best that counts (#845), as the Logbook decides
    /// which laps count; with fewer than two, the best (or the first lap) and another.
    func chooseDefaults() {
        if let current = editor.project.lapComparison {
            (lapData, lap, lapVideo) = (current.lap.dataInputID, current.lap.lap, current.lap.videoInputID)
            (comparedData, comparedLap, comparedVideo) = (
                current.comparedLap.dataInputID, current.comparedLap.lap, current.comparedLap.videoInputID
            )
            comparedSplice = current.comparedSplice
            layout = current.layout
            return
        }
        guard let data = editor.project.dataInputs.first else { return }
        let marks = ReplayModel.lapMarks(of: data, in: editor.project)
        let pair = editor.sessions[data.id].flatMap { BestLapMarks.comparison(in: $0, lapMarks: marks) }
        let first = pair?.lap ?? bestLap(in: data.id)
        lapData = data.id
        comparedData = data.id
        lap = first
        comparedLap = pair?.compared ?? editor.comparableLaps(in: data.id).first { $0.number != first }?.number
        lapVideo = editor.camera(for: data.id)
        comparedVideo = lapVideo
    }
}

extension CompareLapsSheet {
    /// A data input's best lap, as the Logbook reads it, else its first complete lap.
    func bestLap(in dataInputID: InputID) -> Int? {
        guard let session = editor.sessions[dataInputID], let input = editor.project.input(dataInputID),
            let best = BestLapMarks.bestLapNumber(
                of: session, lapMarks: ReplayModel.lapMarks(of: input, in: editor.project))
        else { return editor.comparableLaps(in: dataInputID).first?.number }
        return best
    }
}

extension TimerInspector {
    /// What *Compare with* offers: *Compared lap* only while the project compares laps (#154).
    var references: [LapReference] {
        let comparing = editor.project.lapComparison != nil || params.deltaReference == .comparedLap
        return LapReference.allCases.filter { comparing || $0 != .comparedLap }
    }
}
