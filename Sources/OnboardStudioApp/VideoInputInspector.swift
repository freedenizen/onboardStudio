import ProjectModel
import SwiftUI

/// Picture, chroma-key and audio sections for a video input.
struct VideoInputInspector: View {
    @Bindable var editor: EditorModel
    let input: Input
    let settings: VideoInputSettings

    var body: some View {
        Section("Files") {
            ClipRow(name: input.source.path, index: nil, editor: editor, inputID: input.id, count: settings.clips.count)
            ForEach(Array(settings.clips.enumerated()), id: \.offset) { index, clip in
                ClipRow(
                    name: clip.source.path, index: index, editor: editor, inputID: input.id, count: settings.clips.count
                )
                ClipTrimRow(clip: clip, index: index, editor: editor, inputID: input.id)
            }
            // Side by side where the column is wide enough, else one above the other: never cut
            // to "Add Follow…" (#759).
            ViewThatFits(in: .horizontal) {
                HStack { addButtons }
                VStack(alignment: .leading) { addButtons }
            }
            Text(
                settings.clips.isEmpty
                    ? "Files listed here play back to back as one continuous clip (camera chapters)."
                    : "\(settings.clips.count + 1) files play as one clip; trim, sync and picture cover them all."
            )
            .font(.caption).foregroundStyle(.secondary)
        }
        // Crop (#274): this camera's own picture — cut off what should never show, turn it, flip
        // it — as Photos' Crop tool groups them. Which part of the shot every video shows is
        // Frame, in the project inspector.
        Section("Crop") {
            Button("Crop on Preview") { editor.beginCropping(input.id) }
                .disabled(editor.pictureTool != nil)
                .help("Drag the crop over the whole picture on the preview (⇧C)")
                .accessibilityIdentifier("crop.onPreview")
            SliderField(
                "Top", value: field(\.crop.top, name: "Crop Picture"), in: 0...0.45, scale: .percent, unit: "%",
                identifier: "crop.top")
            SliderField(
                "Bottom", value: field(\.crop.bottom, name: "Crop Picture"), in: 0...0.45, scale: .percent,
                unit: "%", identifier: "crop.bottom")
            SliderField(
                "Left", value: field(\.crop.left, name: "Crop Picture"), in: 0...0.45, scale: .percent, unit: "%",
                identifier: "crop.left")
            SliderField(
                "Right", value: field(\.crop.right, name: "Crop Picture"), in: 0...0.45, scale: .percent,
                unit: "%", identifier: "crop.right")
            Picker("Rotation", selection: field(\.rotation, name: "Rotate Picture")) {
                Text("0°").tag(0.0)
                Text("90°").tag(90.0)
                Text("180°").tag(180.0)
                Text("270°").tag(270.0)
            }
            .accessibilityIdentifier("crop.rotation")
            HStack {
                Text("Flip")
                Spacer()
                Toggle("Horizontal", isOn: field(\.mirror.horizontal, name: "Mirror Picture")).toggleStyle(.button)
                Toggle("Vertical", isOn: field(\.mirror.vertical, name: "Mirror Picture")).toggleStyle(.button)
            }
            ResetCropButton(editor: editor, inputID: input.id, settings: settings)
            Text(
                "This clip's own picture: cut off what should never show, such as a visor edge or the bonnet. "
                    + "To choose which part of the shot every clip shows, use Frame in the video's inspector."
            )
            .font(.caption).foregroundStyle(.secondary)
        }
        // While a picture tool is open these show what it does, and wait: a change here would be
        // an undo step inside a session that is meant to be one.
        .disabled(editor.pictureTool != nil)
        Section("Colour") {
            SliderField(
                "Brightness", value: field(\.color.brightness, name: "Adjust Colour"), in: 0...2, scale: .percent,
                unit: "%")
            SliderField(
                "Contrast", value: field(\.color.contrast, name: "Adjust Colour"), in: 0...2, scale: .percent,
                unit: "%")
            SliderField(
                "Saturation", value: field(\.color.saturation, name: "Adjust Colour"), in: 0...2, scale: .percent,
                unit: "%")
            SliderField(
                "Hue", value: field(\.color.hue, name: "Adjust Colour"), in: -180...180, step: 1, unit: "°")
            SliderField(
                "Sharpness", value: field(\.color.sharpness, name: "Adjust Colour"), in: 0...2, scale: .percent,
                unit: "%")
            Button("Reset Colour") { update("Reset Colour") { $0.color = .neutral } }.disabled(settings.color.isNeutral)
        }
        Section("Lens") {
            Picker("Unwrap", selection: field(\.lens.mode, name: "Change Lens")) {
                ForEach(LensMode.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            if settings.lens.isActive {
                if settings.lens.mode == .fisheye {
                    SliderField(
                        "Source FOV", value: field(\.lens.fov, name: "Change Lens FOV"), in: 100...250, step: 1,
                        unit: "°")
                }
                SliderField(
                    "View FOV", value: field(\.lens.outputFov, name: "Change Lens Zoom"), in: 40...150, step: 1,
                    unit: "°")
                SliderField("Yaw", value: field(\.lens.yaw, name: "Pan Lens"), in: -180...180, step: 1, unit: "°")
                SliderField("Pitch", value: field(\.lens.pitch, name: "Tilt Lens"), in: -90...90, step: 1, unit: "°")
                SliderField("Roll", value: field(\.lens.roll, name: "Roll Lens"), in: -180...180, step: 1, unit: "°")
                Button("Reset View") {
                    update("Reset Lens") { $0.lens = LensSettings(mode: $0.lens.mode, fov: $0.lens.fov) }
                }
                Text(
                    settings.lens.mode == .fisheye
                        ? "Straightens a fisheye picture; set the source FOV to the lens's horizontal field of view."
                        : "Shows a flat window into the 360° panorama; pan with yaw and pitch."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        StabilisationSection(editor: editor, input: input, settings: settings)
        Section("Chroma Key") {
            Toggle(
                "Make a colour transparent",
                isOn: Binding(
                    get: { settings.chromaKey != nil },
                    set: { on in update("Toggle Chroma Key") { $0.chromaKey = on ? ChromaKey() : nil } }))
            if let key = settings.chromaKey {
                ColorPicker(
                    "Key colour",
                    selection: Binding(
                        get: { Color(key.color) },
                        set: { color in update("Change Key Colour") { $0.chromaKey?.color = RGBAColor(color) } }),
                    supportsOpacity: false)
                SliderField(
                    "Tolerance",
                    value: Binding(
                        get: { key.tolerance },
                        set: { v in update("Change Key Tolerance") { $0.chromaKey?.tolerance = v } }),
                    in: 0.02...1, scale: .percent, unit: "%")
                SliderField(
                    "Softness",
                    value: Binding(
                        get: { key.softness },
                        set: { v in update("Change Key Softness") { $0.chromaKey?.softness = v } }),
                    in: 0...0.5, scale: .percent, unit: "%")
            }
        }
        Section("Audio") {
            Toggle("Include audio", isOn: field(\.includeAudio, name: "Toggle Audio"))
            if settings.includeAudio {
                Toggle("Mute", isOn: field(\.audio.isMuted, name: "Mute Audio"))
                SliderField(
                    "Volume", value: field(\.audio.volume, name: "Change Volume"), in: 0...2, scale: .percent,
                    unit: "%")
                SliderField(
                    "Balance", value: field(\.audio.balance, name: "Change Balance"), in: -1...1, scale: .percent,
                    unit: "%", minimumLabel: "L", maximumLabel: "R")
                Picker("Channels", selection: field(\.audio.channels, name: "Change Channels")) {
                    Text("Stereo").tag(AudioChannelSelection.stereo)
                    Text("Mono").tag(AudioChannelSelection.mono)
                    Text("Left only").tag(AudioChannelSelection.left)
                    Text("Right only").tag(AudioChannelSelection.right)
                }
            }
        }
    }

    @ViewBuilder var addButtons: some View {
        Button("Add Files…") { editor.addClips(to: input.id) }.fixedSize()
        Button("Add Following Chapters") { editor.addFollowingChapters(to: input.id) }.fixedSize()
    }

    func field<T>(_ keyPath: WritableKeyPath<VideoInputSettings, T>, name: String) -> Binding<T> {
        Binding(get: { settings[keyPath: keyPath] }, set: { value in update(name) { $0[keyPath: keyPath] = value } })
    }

    func update(_ name: String, _ change: (inout VideoInputSettings) -> Void) {
        var new = settings
        change(&new)
        editor.updateInput(input.id, name: name) { $0.kind = .video(new) }
    }
}

/// One file of a clip sequence with reorder/remove controls.
struct ClipRow: View {
    let name: String
    /// `nil` for the input's own (first) file.
    let index: Int?
    let editor: EditorModel
    let inputID: InputID
    let count: Int

    var body: some View {
        HStack {
            Image(systemName: "film").foregroundStyle(.secondary).accessibilityHidden(true)
            Text((name as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            if let index {
                Button {
                    editor.moveClip(index, by: -1, in: inputID)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Play this file earlier in the sequence")
                .accessibilityLabel("Move File Up")
                Button {
                    editor.moveClip(index, by: 1, in: inputID)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(index == count - 1)
                .help("Play this file later in the sequence")
                .accessibilityLabel("Move File Down")
                Button(role: .destructive) {
                    editor.removeClip(index, from: inputID)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .help("Remove this file from the sequence")
                .accessibilityLabel("Remove File")
            } else {
                Text("first").font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
    }
}

/// Start/end inside one clip's file, the gap before it and its speed: two fields to a row, each
/// labelled above it, so that the inspector's narrowest column (280 pt) reads every label on one
/// line (#759). Four in a row squeezed the labels to a letter a line.
struct ClipTrimRow: View {
    let clip: VideoClip
    let index: Int
    let editor: EditorModel
    let inputID: InputID

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Indents the trim under the file name by exactly the film icon's width, at any text size.
            Image(systemName: "film").hidden().accessibilityHidden(true)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    cell("In (s)", identifier: "in", value: trimStart)
                    cell("Out (s)", identifier: "out", value: trimEnd)
                }
                GridRow {
                    cell("Gap before (s)", identifier: "gap", value: gapBefore)
                    cell("Speed", identifier: "speed", value: speed)
                }
            }
        }
        .help("In/Out trim this file (0 = whole file); the gap is black before it; speed 2 plays it twice as fast.")
    }

    /// A field with its label above it, one line, the field as wide as its column.
    func cell(_ title: String, identifier: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                .accessibilityIdentifier("clip.\(index).\(identifier).label")
            // No title of its own: in a form a hidden one is read out as well as the modifier's (#1028).
            NumberField("", value: value, fractionDigits: 0...2)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(title)
                .accessibilityIdentifier("clip.\(index).\(identifier)")
        }
        .gridColumnAlignment(.leading)
    }

    var trimStart: Binding<Double> {
        Binding(
            get: { clip.trim.start ?? 0 },
            set: { v in editor.updateClip(index, in: inputID, name: "Trim File") { $0.trim.start = v > 0 ? v : nil } })
    }

    var trimEnd: Binding<Double> {
        Binding(
            get: { clip.trim.end ?? 0 },
            set: { v in editor.updateClip(index, in: inputID, name: "Trim File") { $0.trim.end = v > 0 ? v : nil } })
    }

    var gapBefore: Binding<Double> {
        Binding(
            get: { clip.gapBefore },
            set: { v in editor.updateClip(index, in: inputID, name: "Change File Gap") { $0.gapBefore = max(0, v) } })
    }

    var speed: Binding<Double> {
        Binding(
            get: { clip.speed },
            set: { v in
                editor.updateClip(index, in: inputID, name: "Change File Speed") { $0.speed = min(max(v, 0.1), 16) }
            })
    }
}

/// Reset Crop (#759): the same button, the same undo step, in the video's inspector and in the
/// inspector of a Camera object showing it.
struct ResetCropButton: View {
    let editor: EditorModel
    let inputID: InputID
    let settings: VideoInputSettings
    var identifier = "crop.reset"

    var body: some View {
        Button("Reset Crop") { editor.resetCrop(inputID) }
            .disabled(!settings.hasPictureChanges || editor.pictureTool != nil)
            .help("Show this clip's whole picture again, upright and unflipped")
            .accessibilityIdentifier(identifier)
    }
}

extension Color {
    init(_ color: RGBAColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension RGBAColor {
    init(_ color: Color) {
        let resolved = color.resolve(in: EnvironmentValues())
        self.init(
            red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue),
            alpha: Double(resolved.opacity))
    }
}
