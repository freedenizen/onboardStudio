import AppKit
import ProjectModel
import SwiftUI
import TelemetryKit

/// Frame (#274): which part of the shot the finished video shows, the same for every video so
/// chapters and cameras stay framed alike (project inspector). A video's own crop is Crop, in the
/// video inspector.
struct CameraFramingSection: View {
    @Bindable var editor: EditorModel

    var body: some View {
        let framing = editor.project.settings.framing
        Section("Frame (all clips)") {
            Button("Frame on Preview") { editor.beginFraming() }
                .disabled(!editor.canFramePicture)
                .help("Drag the frame over the whole shot on the preview (⇧T)")
                .accessibilityIdentifier("frame.onPreview")
            SliderField(
                "Zoom", value: binding(\.zoom, "Zoom Frame"), in: 1...4, step: 0.05,
                scale: .plain(fractionDigits: 2), unit: "×", identifier: "frame.zoom")
            SliderField(
                "Horizontal", value: offset(\.centerX), in: -100...100, step: 1, unit: "%",
                identifier: "frame.horizontal"
            )
            .disabled(framing.zoom <= 1)
            .help("Move the framed window left or right; there is room to move it once zoomed in")
            SliderField(
                "Vertical", value: offset(\.centerY), in: -100...100, step: 1, unit: "%", identifier: "frame.vertical"
            )
            .disabled(framing.zoom <= 1)
            .help("Move the framed window up or down; there is room to move it once zoomed in")
            Text(
                "Zoom in, then move the window: its position is an offset from the centre, as a percentage of the "
                    + "frame. On the preview, drag the zoomed picture to move it."
            )
            .font(.caption).foregroundStyle(.secondary)
            // An edge trim shared by every video, from before this was Frame; kept, since projects
            // use it, but below the zoom that is usually what is wanted.
            SliderField(
                "Trim top", value: binding(\.crop.top, "Trim Frame"), in: 0...0.45, scale: .percent, unit: "%")
            SliderField(
                "Trim bottom", value: binding(\.crop.bottom, "Trim Frame"), in: 0...0.45, scale: .percent, unit: "%")
            SliderField(
                "Trim left", value: binding(\.crop.left, "Trim Frame"), in: 0...0.45, scale: .percent, unit: "%")
            SliderField(
                "Trim right", value: binding(\.crop.right, "Trim Frame"), in: 0...0.45, scale: .percent, unit: "%")
            Button("Reset Frame") { editor.setFraming({ $0 = .none }, name: "Reset Frame") }
                .disabled(framing.isIdentity)
                .help("Show the whole shot again, for every clip")
            Text("Trimming cuts the same amount from every clip's edges before zooming, on top of its own crop.")
                .font(.caption).foregroundStyle(.secondary)
        }
        // While the frame is being dragged on the preview these show it, and wait: a change here
        // would be an undo step inside a session that is meant to be one.
        .disabled(editor.pictureTool != nil)
    }

    /// Centre 0…1 shown as −100…100 (0 = centred), like an editor's position control.
    func offset(_ keyPath: WritableKeyPath<CameraFraming, Double>) -> Binding<Double> {
        Binding(
            get: { (editor.project.settings.framing[keyPath: keyPath] - 0.5) * 200 },
            set: { value in
                editor.setFraming({ $0[keyPath: keyPath] = min(max(value / 200 + 0.5, 0), 1) }, name: "Move Frame")
            })
    }

    func binding<T>(_ keyPath: WritableKeyPath<CameraFraming, T>, _ name: String) -> Binding<T> {
        Binding(
            get: { editor.project.settings.framing[keyPath: keyPath] },
            set: { value in editor.setFraming({ $0[keyPath: keyPath] = value }, name: name) })
    }
}

/// The guided checklist shown while a project is being put together.
struct GettingStartedSection: View {
    @Bindable var editor: EditorModel
    @AppStorage(Preferences.showGettingStarted.key) private var show = true

    var body: some View {
        if show {
            Section {
                ForEach(editor.gettingStartedSteps) { step in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(step.done ? Color.green : Color.secondary)
                            .padding(.top, 2)
                            .accessibilityLabel(step.done ? "Done" : "To Do")
                            .help(step.done ? "Done" : "Still to do")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).fontWeight(step.done ? .regular : .semibold)
                                .foregroundStyle(step.done ? .secondary : .primary)
                            if !step.done {
                                Text(step.detail).font(.caption).foregroundStyle(.secondary)
                                StepButtons(
                                    editor: editor, step: step, identifier: "gettingStarted.action", wraps: true
                                )
                                .controlSize(.small).padding(.top, 2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                HStack {
                    Button("Open the User Guide") { HelpLinks.open(.userGuide) }.controlSize(.small)
                    Spacer()
                    Button("Hide") { show = false }.controlSize(.small)
                }
            } header: {
                Text("Getting Started")
            }
        }
    }

    static func label(for action: GettingStartedStep.Action) -> String {
        switch action {
        case .addVideo: "Add Clip…"
        case .addData: "Add Data File…"
        case .useEmbedded: "Use the GoPro's GPS"
        case .sync: "Synchronize with Clip…"
        case .lineUpInLogbook: LineUpInLogbookButton.title
        case .applyTemplate: "Apply the Classic Dash Template"
        case .mapAttributes, .completeAttributes, .checkScales: "Map Attributes…"
        case .export: "Export Video…"
        }
    }

    static func perform(_ action: GettingStartedStep.Action, in editor: EditorModel) {
        switch action {
        case .addVideo: editor.addVideo()
        case .addData: editor.addData()
        case .useEmbedded: if let video = editor.project.videoInputs.first { editor.useEmbeddedTelemetry(of: video.id) }
        case .sync:
            if let data = editor.project.dataInputs.first, editor.suggestedSync(for: data.id) != nil {
                editor.autoSync(data.id)
            } else {
                editor.showSyncWizard = true
            }
        case .applyTemplate: if let template = ProjectTemplate.builtIn.first { editor.apply(template) }
        // Opened by `StepButtons`, which has the window to open; nothing to do from here.
        case .mapAttributes, .completeAttributes, .checkScales, .lineUpInLogbook: break
        case .export: if editor.canExport { editor.showExport = true }
        }
    }
}

/// What an empty project shows in place of the preview.
struct WelcomeOverlay: View {
    let editor: EditorModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 56)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Turn your clips and data into a video with gauges").font(.title2)
                .accessibilityIdentifier("welcome.title")
            Text(
                "Add the clip, add the data log (or use the GoPro's own GPS), then place gauges and export."
            )
            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            HStack(spacing: 12) {
                Button {
                    editor.addVideo()
                } label: {
                    Label("Add Clip…", systemImage: "video.badge.plus")
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("welcome.addVideo")
                Button {
                    SampleProject.open()
                } label: {
                    Label("Open the Sample Video", systemImage: "play.rectangle")
                }
                .controlSize(.large).disabled(!SampleProject.isAvailable)
            }
            HStack(spacing: 16) {
                Button("User Guide") { HelpLinks.open(.userGuide) }
                Button("Supported Data Formats") { HelpLinks.open(.formats) }
            }
            .buttonStyle(.link).font(.callout)
        }
        .padding(32)
    }
}

/// Where help is. The user guide is a help book inside the app (#700): Help Viewer opens it at a
/// topic, with no network, and the Help menu's search field finds its topics. The other documents
/// — file formats, scripting — live in the repository and open in the browser, as the guide does
/// when the app is run without its bundle (`swift run`).
enum HelpLinks {
    enum Page: String {
        case userGuide = "user-guide.md"
        case formats = "formats.md"
        case scripting = "scripting.md"
        case youtube = "youtube.md"
        case projectFormat = "project-format.md"
        case parity = "parity.md"
    }

    static let base = "https://github.com/freedenizen/onboardStudio/blob/main/docs/"

    /// The help book's name, when this build carries one: the bundle names it and holds its folder.
    static var helpBook: String? {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") as? String,
            let folder = Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookFolder") as? String,
            let resources = Bundle.main.resourceURL,
            FileManager.default.fileExists(atPath: resources.appending(path: folder).path)
        else { return nil }
        return name
    }

    /// Opens `page`: the user guide in Help Viewer, the rest in the browser.
    static func open(_ page: Page) {
        if page == .userGuide, helpBook != nil {
            NSApp.showHelp(nil)
        } else if let url = URL(string: base + page.rawValue) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens the user guide at `topic` (#839): in Help Viewer, the topic's own page of the help book,
    /// which holds the heading and what it says; without the book, the heading on the web.
    static func openGuide(at topic: GuideTopic) {
        if let book = helpBook {
            NSHelpManager.shared.openHelpAnchor(topic.helpBookAnchor, inBook: book)
        } else if let url = URL(string: base + Page.userGuide.rawValue + "#" + topic.anchor) {
            NSWorkspace.shared.open(url)
        }
    }
}

/// The bundled sample project (a short clip with a synthetic data log), copied to Documents so
/// it can be edited and saved.
enum SampleProject {
    static var bundled: URL? { Bundle.main.url(forResource: "Sample", withExtension: "onboardproj") }
    static var isAvailable: Bool { bundled != nil }

    static func open() {
        guard let source = bundled else { return }
        let documents =
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let destination = documents.appending(path: "Onboard Studio Sample.onboardproj")
        do {
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            NSDocumentController.shared.openDocument(withContentsOf: destination, display: true) { _, _, error in
                if let error { NSAlert(error: error).runModal() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Help ▸ Keyboard Shortcuts: every key the app has, by what it acts on.
///
/// The lines wrap, and the window can be made wider or taller; it was 460 points wide by a fixed
/// number in a window sized to it, so a dozen lines were cut and nothing could show them (#866).
/// Each line is held to a `keyboardShortcut` in the menus or a key the preview or a field takes;
/// the Logbook's views are read from the views, so their line cannot fall behind them again.
struct ShortcutsView: View {
    struct Line: Identifiable {
        let keys: String
        let action: String
        var id: String { keys + " " + action }
    }

    struct KeyGroup: Identifiable {
        let title: String
        let lines: [Line]
        var id: String { title }
    }

    static let groups: [KeyGroup] = [
        KeyGroup(
            title: "Videos",
            lines: lines([
                ("⌘N / ⌘O / ⌘S", "New, open, save video"),
                ("⌘I", "Add clip"), ("⇧⌘I", "Add camera (new lane)"), ("⇧⌘D", "Add data file"),
                ("⌘Y", "Synchronize with clip, or line it up in the Logbook"),
                ("⌥⌘A", "Map attributes, for the selected data file"),
                ("⌃⌘I", "Show the video's details in the inspector"), ("⌥⌘I", "Show / hide the inspector"),
                ("⌘E", "Export video"), ("⇧⌘E", "Export a lap as a vertical video"),
                ("⌥⌘L", "Show activity: everything the status line has said"), ("⌘Z / ⇧⌘Z", "Undo / redo"),
            ])),
        KeyGroup(
            title: "Objects and the Picture",
            lines: lines([
                (
                    "← → ↑ ↓",
                    "With an object selected, nudge it 1 px (or the step set in Settings); ⇧ for ten times that"
                ),
                ("⇧ while resizing", "Keep the object's aspect ratio"), ("⌫", "Delete the selected object"),
                ("⌘X / ⌘C / ⌘V", "Cut / copy / paste the selected objects, into this video or another"),
                ("⌘D", "Duplicate the selected objects"),
                ("⇧⌘A", "Deselect all: the inspector shows the video"),
                ("⌥⌘G / ⇧⌥⌘G", "Group / ungroup"), ("⌘L", "Lock / unlock"),
                ("⌥⌘C / ⌥⌘V", "Copy / paste an object's style"),
                ("⇧⌘F / ⇧⌘B", "Bring to front / send to back; with ⌥, one place"),
                ("⇧C / ⇧T", "Crop / frame the picture on the preview"),
                ("↑ ↓", "In a number field, add or subtract one"), ("⌘↩", "In a script, apply it"),
            ])),
        KeyGroup(
            title: "Playback and the Timeline",
            lines: lines([
                ("Space", "Play / pause"), (", .", "Step one frame"),
                ("← →", "With nothing selected, step one frame"), ("Home", "Go to start"),
                ("J / K / L", "Play backward / stop / play forward"), ("I / O", "Mark in / out"),
                ("⌥X", "Clear in and out"), ("⇧H", "Hold the frame at the playhead"),
                ("M / ⌘M", "Add a marker at the playhead; ⌘M names it too"),
                ("⇧↑ / ⇧↓", "Previous / next marker"), ("⌥↑ / ⌥↓", "Previous / next lap"),
                ("⌘K", "Add timeline segment at playhead"), ("⌘\\", "Split the selected clip at the playhead"),
                ("⇧[ / ⇧]", "Trim the selected clip's start / end to the playhead"),
                ("⌘= / ⌘-", "Zoom the timeline in / out"), ("⇧Z", "Zoom the timeline to fit"),
                ("N", "Snapping on / off"),
            ])),
        KeyGroup(
            title: "Coaching",
            lines: lines([
                ("⌃⌘C", "Coaching: where a lap lost time, corner by corner; in the Logbook, the selected session's"),
                ("⌘[", "In the walkthrough, the step before"),
            ])),
        KeyGroup(
            title: "Logbook",
            lines: lines([
                ("⌃⌘L", "Open the Logbook"), ("⌥⌘N", "New track day"),
                LogbookWindow.LogbookView.shortcutsLine,
                ("⇧⌘N", "A new video from the selected session"), ("⌘F", "Find sessions"),
                ("⇧⌘R / ⌘⌫", "Show the session's file in the Finder / remove it from the logbook"),
            ])),
        KeyGroup(
            title: "Windows and Help",
            lines: lines([
                ("⌃⌘R", "Replay"),
                ("⌥⌘A", "Map attributes: the video's selected file; in the Logbook, the selected session's car"),
                ("⌘1 / ⌘2 / ⌘F", "In the attribute window: attributes, import report, filter"),
                ("⌃⌘S", "Show / hide the sidebar"), ("⌘?", "This guide, in Help Viewer"),
            ])),
    ]

    private static func lines(_ pairs: [(keys: String, action: String)]) -> [Line] {
        pairs.map { Line(keys: $0.keys, action: $0.action) }
    }

    var body: some View {
        // The heading stands above the list rather than scrolling with it: scrolled, it and the
        // first rows went up under the window's title and showed through it (#895).
        VStack(alignment: .leading, spacing: 0) {
            Text("Keyboard Shortcuts").font(.title2)
                .accessibilityAddTraits(.isHeader)
                .padding([.horizontal, .top], 24).padding(.bottom, 12)
            Divider()
            ScrollView {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 6) {
                    ForEach(Self.groups) { group in
                        GridRow {
                            Text(group.title).font(.headline).padding(.top, 8)
                                .accessibilityAddTraits(.isHeader)
                                .gridCellColumns(2)
                        }
                        ForEach(group.lines) { line in
                            GridRow {
                                Text(line.keys).font(.system(.body, design: .monospaced))
                                    .fixedSize()
                                // Wraps rather than cuts, at any width and any text size.
                                Text(line.action)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(24)
            }
        }
        // Wide enough for the longest line at the usual text size; narrower, the lines wrap.
        .frame(minWidth: 420, idealWidth: 660, maxWidth: 1000, minHeight: 300, idealHeight: 640)
    }
}

/// A step's button — or, for gauges with nothing to draw, its two: the window where a column is
/// mapped to what the gauge reads, and the way to take the gauges out (#658).
struct StepButtons: View {
    let editor: EditorModel
    let step: GettingStartedStep
    let identifier: String
    /// Whether the two may go on two rows, as in the inspector, where they do not fit side by
    /// side. In the bar over the preview they are one row: a wrapping row there took every point
    /// of width it was offered and pushed the pane wider than the window had for it.
    var wraps = false

    var body: some View {
        if step.action == .mapAttributes {
            if wraps { FlowLayout { dataButtons } } else { HStack { dataButtons } }
        } else if step.action == .completeAttributes {
            // Map Attributes… alone: a G plot drawing one axis is not one to remove (#817).
            OpenAttributeWindowButton(
                GettingStartedSection.label(for: step.action), identifier: identifier,
                scope: AttributeMappingWindow.scope(for: editor), focusesWaiting: true
            )
            .fixedSize()
        } else if step.action == .checkScales {
            if wraps { FlowLayout { scaleButtons } } else { HStack { scaleButtons } }
        } else if step.action == .lineUpInLogbook {
            LineUpInLogbookButton(editor: editor, identifier: identifier)
        } else {
            Button(GettingStartedSection.label(for: step.action)) {
                GettingStartedSection.perform(step.action, in: editor)
            }
            .accessibilityIdentifier(identifier)
        }
    }

    /// Map Attributes…, to choose another column, and the way to the first gauge's inspector,
    /// which says what it reads and has its scale (#789).
    @ViewBuilder private var scaleButtons: some View {
        OpenAttributeWindowButton(
            GettingStartedSection.label(for: step.action), identifier: identifier,
            scope: AttributeMappingWindow.scope(for: editor)
        )
        .fixedSize()
        Button("Select Gauge") {
            if let first = editor.objectsOffScale.first { editor.selectedObjectID = first.id }
        }
        .fixedSize()
        .help("Select the first gauge that reads off its scale, to see what it reads and change its scale")
        .accessibilityIdentifier("\(identifier).select")
    }

    /// Map Attributes… and Remove Them, neither losing the end of its name.
    @ViewBuilder private var dataButtons: some View {
        // The window lists the attributes the gauges wait for and puts the keyboard on the first
        // one's column (#755): what the step sent the user to map is where they land.
        OpenAttributeWindowButton(
            GettingStartedSection.label(for: step.action), identifier: identifier,
            scope: AttributeMappingWindow.scope(for: editor), focusesWaiting: true
        )
        .fixedSize()
        Button(ObjectsWithoutDataWording.removeTitle(editor.objectsWithoutData.count)) {
            editor.removeObjectsWithoutData()
        }
        .fixedSize()
        .help("Take the gauges with nothing to draw out of the video; Edit ▸ Undo brings them back")
        .accessibilityIdentifier("\(identifier).remove")
    }
}
