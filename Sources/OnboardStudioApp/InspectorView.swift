import MediaKit
import ProjectModel
import SwiftUI
import TelemetryKit

struct InspectorView: View {
    @Bindable var editor: EditorModel

    var body: some View {
        Form {
            // Identified by what they inspect, so choosing another object of the same kind builds
            // fresh fields rather than handing the last one's half-typed text to the new one: a
            // text field commits what was typed when it goes, to the thing it was typed for (#205).
            if editor.hasMultipleSelection {
                MultipleSelectionInspector(editor: editor)
            } else if let object = editor.selectedObject {
                ObjectInspector(editor: editor, object: object).id(object.id)
            } else if let marker = editor.selectedMarker {
                MarkerInspector(editor: editor, marker: marker).id(marker.id)
            } else if let segment = editor.selectedSegment {
                SegmentInspector(editor: editor, segment: segment).id(segment.id)
            } else if let input = editor.selectedInput {
                InputInspector(editor: editor, input: input).id(input.id)
            } else {
                ProjectInspector(editor: editor)
            }
        }
        .formStyle(.grouped)
        // A new form for each thing inspected, so it opens at its top: one form whose contents
        // were replaced kept the last one's scroll, and the next object's heading and first rows
        // were above the top (#894).
        .id(inspected)
    }

    /// What the inspector shows, as a key that changes when the selection does.
    private var inspected: String {
        if editor.hasMultipleSelection { return "selection" }
        if let object = editor.selectedObject { return "object.\(object.id)" }
        if let marker = editor.selectedMarker { return "marker.\(marker.id)" }
        if let segment = editor.selectedSegment { return "segment.\(segment.id)" }
        if let input = editor.selectedInput { return "input.\(input.id)" }
        return "project"
    }
}

// MARK: - Input

struct InputInspector: View {
    @Bindable var editor: EditorModel
    let input: Input

    @ViewBuilder var videoStartButtons: some View {
        Button("Start After Previous Video") { editor.chainAfterPreviousVideo(input.id) }
            .fixedSize()
            .disabled(editor.previousVideo(before: input.id) == nil)
        Button("Start at 0") { editor.setOffset(of: input.id, to: 0, name: "Move Video to Start") }
            .fixedSize()
            .disabled(input.sync.offsetInProject == 0)
    }

    var body: some View {
        Section(input.kind.isVideo ? "Video" : "Data") {
            LabeledContent("File", value: input.source.path).font(.caption)
            if let problem = editor.problems[input.id] {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.yellow).font(.callout)
                Button("Relink…") { editor.relink(input.id) }
            }
            CommittingTextField("Label", text: binding(\.label, name: "Rename Input"))
                .accessibilityIdentifier("input.label")
            if let session = editor.sessions[input.id] {
                LabeledContent("Format", value: session.info.sourceFormat)
                LabeledContent("Channels", value: session.importReport.channelsFigure(channels: session.channels.count))
                LabeledContent("Laps", value: "\(session.laps.count)")
                if let range = session.timeRange {
                    // A log on the wall clock says when it ran, not a count of seconds since 1970 (#457).
                    LabeledContent(
                        "Time range",
                        value: session.clockRangeText() ?? "\(fmt(range.lowerBound)) – \(fmt(range.upperBound)) s")
                    LabeledContent("Duration", value: "\(fmt(session.duration)) s")
                }
            }
            if let info = editor.loaded?.mediaInfo[input.id] {
                LabeledContent("Size", value: "\(info.width) × \(info.height)")
                LabeledContent("Duration", value: "\(fmt(info.duration)) s")
                LabeledContent("Frame rate", value: fmt(info.nominalFrameRate))
                if info.hasGPMF {
                    Button("Use Embedded GPS") { editor.useEmbeddedTelemetry(of: input.id) }
                    Text("This GoPro recording carries GPS, accelerometer and gyro data.").font(.caption)
                        .foregroundStyle(.secondary)
                } else if let companion = info.companion {
                    Button("Use Sidecar Data (\(companion.displayName))") { editor.useEmbeddedTelemetry(of: input.id) }
                    Text("\(companion.url.lastPathComponent) was recorded with this video.").font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        Section("Synchronization") {
            // Seconds are not grouped in threes: a clock-time position read "1,773,483,132.2" (#457).
            NumberField(
                "Start position in file (s)",
                value: binding(\.sync.startPositionInInput, name: "Change Start Position"), grouped: false
            )
            .accessibilityIdentifier("sync.startPosition")
            if let note = editor.sessions[input.id]?.clockPositionNote(input.sync.startPositionInInput) {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("sync.startPosition.clock")
            }
            NumberField(
                "Offset in project (s)", value: binding(\.sync.offsetInProject, name: "Change Offset"), grouped: false
            )
            .accessibilityIdentifier("sync.offset")
            NumberField("Play speed", value: binding(\.sync.playSpeed, name: "Change Speed"))
                .accessibilityIdentifier("sync.speed")
            if input.kind.isVideo {
                // Whole at the inspector's narrowest, one above the other there (#759): side by
                // side, the first was cut to "Start After Previo…".
                ViewThatFits(in: .horizontal) {
                    HStack { videoStartButtons }
                    VStack(alignment: .leading) { videoStartButtons }
                }
                if let end = editor.end(of: input) {
                    Text("Plays from \(fmt(input.sync.offsetInProject)) s to \(fmt(end)) s of the project.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text("Order").foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        editor.moveInput(input.id, by: -1)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .help("Move up the list").accessibilityLabel("Move Up")
                    .disabled(editor.project.inputs.first?.id == input.id)
                    Button {
                        editor.moveInput(input.id, by: 1)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .help("Move down the list").accessibilityLabel("Move Down")
                    .disabled(editor.project.inputs.last?.id == input.id)
                }
                Text("Drag the video bars in the timeline to move them; videos snap to each other's ends.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if input.kind.isData { DataAlignmentRow(editor: editor, input: input) }
            if !input.kind.isVideo {
                Button("Synchronize with Video…") { editor.showSyncWizard = true }
                if let suggestion = editor.suggestedSync(for: input.id) {
                    Button("Auto-Sync from Timestamps") { editor.autoSync(input.id) }
                    Text("Aligns the data's clock with the video's \(suggestion.videoClock).").font(.caption)
                        .foregroundStyle(.secondary)
                } else if let explanation = editor.clockGapExplanation(for: input.id) {
                    Text(explanation + " Sync by motion or by hand instead.").font(.caption)
                        .foregroundStyle(.secondary)
                }
                if input.kind.isData, !editor.project.videoInputs.isEmpty {
                    if let progress = editor.motionSyncProgress {
                        HStack {
                            if progress > 0 {
                                ProgressView(value: progress) { Text("Analysing picture motion…") }
                            } else {
                                ProgressView { Text("Listening to the audio…") }
                            }
                            Button("Cancel") { editor.cancelMotionSync() }
                        }
                    } else {
                        Button("Auto-Sync by Motion") { editor.motionSync(input.id) }
                            .disabled(editor.motionSyncTask != nil)
                        Text("Matches the video's sound and motion against the log's speed; needs no clocks.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        if case .video(let settings) = input.kind {
            VideoInputInspector(editor: editor, input: input, settings: settings)
        }
        if case .data(let settings) = input.kind {
            DataInputInspector(editor: editor, input: input, settings: settings)
        }
        Section {
            Button("Remove Input", role: .destructive) { editor.removeInput(input.id) }
                .help("Take this file out of the project. Objects that use it stay, ready for another file.")
                .accessibilityIdentifier("input.remove")
        }
    }

    func binding<T>(_ keyPath: WritableKeyPath<Input, T>, name: String) -> Binding<T> {
        Binding(
            get: { editor.project.input(input.id)?[keyPath: keyPath] ?? input[keyPath: keyPath] },
            set: { value in editor.updateInput(input.id, name: name) { $0[keyPath: keyPath] = value } })
    }
}

// MARK: - Display object

struct ObjectInspector: View {
    @Bindable var editor: EditorModel
    let object: DisplayObject

    var body: some View {
        Section(object.kind.typeName) {
            CommittingTextField("Label", text: binding(\.label, name: "Rename Object"))
                .accessibilityIdentifier("object.label")
            if object.kind.needsData {
                Picker("Data", selection: inputBinding) {
                    Text("None").tag(InputID?.none)
                    ForEach(editor.project.dataInputs) { Text($0.label).tag(InputID?.some($0.id)) }
                }
            }
            OverrideRow(editor: editor, object: object, property: .isVisible) {
                Toggle("Visible", isOn: visibleBinding)
            }
            OverrideRow(editor: editor, object: object, property: .opacity) {
                SliderField(
                    "Opacity", value: opacityBinding, in: 0...1, scale: .percent, unit: "%",
                    identifier: "object.opacity")
            }
            Toggle("Locked", isOn: lockedBinding)
                .help("A locked object stays where it is: the preview does not pick it up and the arrow keys leave it")
                .accessibilityIdentifier("object.locked")
            if editor.project.lapComparison != nil {
                Toggle("Shows the compared lap", isOn: followsComparedLapBinding)
                    .help("Draw the compared lap, at the same point round the track, instead of the lap playing")
                    .accessibilityIdentifier("object.followsComparedLap")
            }
        }
        if let reading = editor.offScale(object) {
            OffScaleNotice(object: object, reading: reading)
        }
        Section {
            NumberField("X", value: percent(\.x)).accessibilityIdentifier("object.x")
            NumberField("Y", value: percent(\.y)).accessibilityIdentifier("object.y")
            NumberField("Width", value: percent(\.width)).accessibilityIdentifier("object.width")
            NumberField("Height", value: percent(\.height)).accessibilityIdentifier("object.height")
        } header: {
            OverrideRow(editor: editor, object: object, property: .frame) { Text("Position & Size (% of frame)") }
        }
        kindSection
        ObjectFontSection(editor: editor, object: object)
        Section {
            Button("Delete Object", role: .destructive) {
                editor.selectedObjectID = object.id
                editor.deleteSelectedObject()
            }
        }
    }

    @ViewBuilder var kindSection: some View {
        switch object.kind {
        case .video(let params):
            VideoObjectInspector(editor: editor, object: object, params: params)
        case .shape(let params):
            ShapeInspector(editor: editor, object: object, params: params)
        case .text(let params):
            TextInspector(editor: editor, object: object, params: params)
        case .image(let params):
            ImageObjectInspector(editor: editor, object: object, params: params)
        case .speedometer(let params), .tachometer(let params), .gauge(let params):
            // The scale as it is drawn (#699): the fields show the dial's own numbers, and an
            // edit of one writes the scale in the unit they are in.
            GaugeDesignerInspector(
                editor: editor, object: object, params: params.drawn(in: editor.speedUnit(for: object)))
        case .bar(let params):
            BarInspector(editor: editor, object: object, params: params.drawn(in: editor.speedUnit(for: object)))
        case .graph(let params):
            GraphInspector(editor: editor, object: object, params: params)
        case .gear(let params):
            GearInspector(editor: editor, object: object, params: params)
        case .lapCounter(let params):
            LapCounterInspector(editor: editor, object: object, params: params)
        case .scripted(let params):
            ScriptInspector(editor: editor, object: object, params: params)
        case .indicator(let params):
            IndicatorInspector(editor: editor, object: object, params: params)
        case .steeringWheel(let params):
            SteeringWheelInspector(editor: editor, object: object, params: params)
        case .lapPanel(let params):
            LapPanelInspector(editor: editor, object: object, params: params)
        case .statCard(let params):
            StatCardInspector(editor: editor, object: object, params: params)
        case .sectorPanel(let params):
            SectorPanelInspector(editor: editor, object: object, params: params)
        case .cornerCallout(let params):
            CornerCalloutInspector(editor: editor, object: object, params: params)
        case .trackMap(let params):
            TrackMapInspector(editor: editor, object: object, params: params)
        case .gForce(let params):
            GForceInspector(editor: editor, object: object, params: params)
        case .timer(let params):
            TimerInspector(editor: editor, object: object, params: params)
        case .textData(let params):
            TextDataInspector(editor: editor, object: object, params: params)
        }
    }

    func set(_ kind: DisplayObjectKind) {
        editor.updateObject(object.id, name: "Edit \(object.kind.typeName)") { $0.kind = kind }
    }

    func binding<T>(_ keyPath: WritableKeyPath<DisplayObject, T>, name: String) -> Binding<T> {
        Binding(
            get: { editor.project.displayObject(object.id)?[keyPath: keyPath] ?? object[keyPath: keyPath] },
            set: { value in editor.updateObject(object.id, name: name) { $0[keyPath: keyPath] = value } })
    }

    /// The object as it appears at the playhead (segment overrides applied).
    var resolved: DisplayObject { editor.resolvedObject(object.id) ?? object }

    var visibleBinding: Binding<Bool> {
        Binding(
            get: { resolved.isVisible },
            set: { value in editor.setOverridable(object.id, name: "Toggle Visibility") { $0.isVisible = value } })
    }

    var opacityBinding: Binding<Double> {
        Binding(
            get: { resolved.opacity },
            set: { value in editor.setOverridable(object.id, name: "Change Opacity") { $0.opacity = value } })
    }

    func percent(_ keyPath: WritableKeyPath<UnitRect, Double>) -> Binding<Double> {
        Binding(
            get: { (resolved.frame[keyPath: keyPath] * 100).rounded() },
            set: { value in
                var frame = resolved.frame
                frame[keyPath: keyPath] = value / 100
                // Negative positions and sizes past 100% are legitimate: objects may hang off
                // the frame, as the Glass Cockpit steering wheel does.
                frame = ObjectGeometry.clamped(frame)
                editor.setOverridable(object.id, name: "Move \(editor.project.undoName(forObjects: [object.id]))") {
                    $0.frame = frame
                }
            })
    }

    /// Locks the object, and the rest of its group with it (#90).
    var lockedBinding: Binding<Bool> {
        Binding(
            get: { object.isLocked },
            set: { value in
                let name = editor.project.undoName(forObjects: editor.project.expandingGroups([object.id]))
                editor.edit("\(value ? "Lock" : "Unlock") \(name)") { $0.setLocked(value, [object.id]) }
            })
    }

    var followsComparedLapBinding: Binding<Bool> {
        Binding(
            get: { object.followsComparedLap },
            set: { value in
                editor.updateObject(object.id, name: value ? "Show Compared Lap" : "Show Lap Playing") {
                    $0.followsComparedLap = value
                }
            })
    }

    var inputBinding: Binding<InputID?> {
        Binding(
            get: { object.inputID },
            set: { value in editor.updateObject(object.id, name: "Change Data Source") { $0.inputID = value } })
    }
}

struct SegmentInspector: View {
    @Bindable var editor: EditorModel
    let segment: Segment

    var body: some View {
        Section("Segment") {
            CommittingTextField(
                "Label", text: Binding(get: { segment.label }, set: { editor.renameSegment(segment.id, to: $0) }))
            NumberField(
                "Start (s)", value: Binding(get: { segment.start }, set: { editor.shiftSegment(segment.id, to: $0) }),
                fractionDigits: 0...3)
            Text("Moving a segment shifts every later segment by the same amount.").font(.caption)
                .foregroundStyle(.secondary)
            Button("Go to Segment") { editor.seek(to: segment.start) }
        }
        Section("Overrides") {
            let names = segment.overrides.keys.compactMap { editor.project.displayObject($0)?.label }.sorted()
            if names.isEmpty {
                Text("No object changes yet. Seek into this segment and edit visibility, position or opacity.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(names, id: \.self) { Text($0) }
            }
        }
        Section("Camera Layout") {
            ForEach(LayoutPreset.allCases, id: \.self) { preset in
                Button(preset.displayName) {
                    editor.seek(to: segment.start)
                    editor.applyLayout(preset)
                }
            }
            .disabled(editor.project.videoObjects.isEmpty)
        }
        Section {
            Button("Delete Segment", role: .destructive) { editor.deleteSegment(segment.id) }
        }
    }
}

// MARK: - Controls

struct ChannelPicker: View {
    let editor: EditorModel
    let object: DisplayObject
    @Binding var selection: String
    var title = "Channel"

    var body: some View {
        let session = object.inputID.flatMap { editor.sessions[$0] }
        let available = session?.orderedChannels.map(\.role.identifier) ?? []
        let missing = !selection.isEmpty && !available.isEmpty && !available.contains(selection)
        let options = (selection.isEmpty ? [""] : missing ? [selection] : []) + available
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { option in
                Text(option.isEmpty ? "Choose a channel…" : ChannelRole.pickerTitle(forIdentifier: option)).tag(option)
            }
        }
        if missing {
            Label(
                "“\(ChannelRole.pickerTitle(forIdentifier: selection))” is not in this data input; pick one of "
                    + "its channels.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .foregroundStyle(.yellow).font(.caption)
        } else if selection.isEmpty, !available.isEmpty {
            Label("This object needs a channel.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow).font(.caption)
        }
    }
}

private func fmt(_ value: Double) -> String {
    value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.2f", value)
}

/// The selected marker: what it is called, what colour it is, and how long it runs.
struct MarkerInspector: View {
    @Bindable var editor: EditorModel
    let marker: Marker

    var body: some View {
        Section("Marker") {
            CommittingTextField(
                "Name",
                text: Binding(
                    get: { marker.name },
                    set: { editor.renameMarker(marker.id, to: $0) })
            )
            .accessibilityIdentifier("marker.name")
            ColorPicker(
                "Colour",
                selection: Binding(
                    get: { Color(marker.colour) },
                    set: { colour in
                        editor.updateMarker(marker.id, name: "Recolour Marker") { $0.colour = RGBAColor(colour) }
                    }
                ))
            // 0 keeps it a flag; anything more draws it as a bar, which is how a sector or an
            // incident that lasts is told apart from a moment.
            NumberField(
                "Length (s)",
                value: Binding(
                    get: { marker.duration },
                    set: { value in
                        editor.updateMarker(marker.id, name: "Resize Marker") { $0.duration = max(0, value) }
                    }), fractionDigits: 0...2)
            CommittingTextField(
                "Note",
                text: Binding(
                    get: { marker.note },
                    set: { note in editor.updateMarker(marker.id, name: "Annotate Marker") { $0.note = note } }),
                axis: .vertical)
            if let input = marker.inputID.flatMap(editor.project.input) {
                Text("Belongs to \(input.label), so it moves when that input is re-synced.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Belongs to the timeline, so it stays at this time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Delete Marker", role: .destructive) { editor.deleteMarker(marker.id) }
        }
    }
}
