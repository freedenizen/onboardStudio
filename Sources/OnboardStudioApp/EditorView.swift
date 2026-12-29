import ProjectModel
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @State private var editor: EditorModel
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preferences.tourSeen.key) private var tourSeen = false
    @AppStorage(Preferences.attributeMappings.key) private var globalMappings = Preferences.attributeMappings.unset
    @AppStorage(Preferences.mapColorRamp.key) private var mapColorRamp = Preferences.mapColorRamp.unset

    /// Where the document is saved, as SwiftUI has it now: `nil` until a new project is saved.
    private let fileURL: URL?

    init(document: ProjectDocument, fileURL: URL?) {
        _editor = State(initialValue: EditorModel(document: document, fileURL: fileURL))
        self.fileURL = fileURL
    }

    var body: some View {
        // A plain split view holds the inspector: SwiftUI's `.inspector` adds twice its ideal width to
        // the window's minimum, which kept the window from fitting 1024-point displays.
        HSplitView {
            NavigationSplitView {
                SidebarView(editor: editor)
                    .navigationSplitViewColumnWidth(min: 180, ideal: 240)
            } detail: {
                VStack(spacing: 0) {
                    if editor.pictureTool != nil {
                        PictureToolBar(editor: editor)
                        Divider()
                    } else {
                        BarAbovePreview(editor: editor)
                    }
                    PreviewView(editor: editor)
                    Divider()
                    // Under the preview, not over it: manual sync is judged by looking at the
                    // picture while nudging, which a sheet made impossible.
                    if editor.showSyncWizard {
                        SyncPanelView(editor: editor)
                        Divider()
                    }
                    TransportView(editor: editor)
                    // First pick of the room after the fixed bars, so a second and third data
                    // file each get a lane (#868); the preview's minimum is kept back from it.
                    TimelineView(editor: editor)
                        .layoutPriority(1)
                        // Over the foot of the timeline, where the file's own lane is, rather than a
                        // row of its own: a row that came and went with every read changed the
                        // column's least height, and on CI's screen the window then left the
                        // screen and AppKit stopped the app (#877). An overlay takes no height.
                        .overlay(alignment: .bottom) {
                            if !editor.dataFilesBeingRead.isEmpty {
                                DataReadingLine(names: editor.dataFilesBeingRead)
                            }
                        }
                    StatusLineView(editor: editor)
                }
            }
            .frame(minWidth: 700)
            .layoutPriority(1)
            if editor.showInspector {
                InspectorView(editor: editor)
                    .frame(minWidth: 280, idealWidth: 300, maxWidth: 460)
            }
        }
        .toolbar { EditorToolbar(editor: editor) }
        .overlay { TourOverlay(editor: editor) }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            Task { @MainActor in
                var urls: [URL] = []
                for provider in providers {
                    if let url = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? URL {
                        urls.append(url)
                    } else if let data = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier)
                        as? Data,
                        let url = URL(dataRepresentation: data, relativeTo: nil)
                    {
                        urls.append(url)
                    }
                }
                editor.addDroppedFiles(urls.sorted { $0.lastPathComponent < $1.lastPathComponent })
            }
            return true
        }
        .focusedSceneValue(\.editor, editor)
        .background(EditorWindowLink(editor: editor))
        .background(LogbookFollower(editor: editor))
        .sheet(isPresented: $editor.showExport) { ExportSheet(editor: editor) }
        .sheet(item: $editor.clipRequest) { request in VerticalClipSheet(editor: editor, request: request) }
        .sheet(isPresented: $editor.showDebrief) { DebriefSheet(editor: editor) }
        .sheet(item: $editor.trackDayRequest) { request in TrackDayImportSheet(editor: editor, request: request) }
        .sheet(item: $editor.whoseFileRequest) { request in WhoseFileSheet(editor: editor, request: request) }
        .sheet(isPresented: $editor.showSaveTemplate) { SaveTemplateSheet(editor: editor) }
        .sheet(isPresented: $editor.showCompareLaps) { CompareLapsSheet(editor: editor) }
        .sheet(item: $editor.uploadURL) { url in UploadSheet(file: url) }
        .alert(
            "Problem",
            isPresented: Binding(get: { editor.errorMessage != nil }, set: { if !$0 { editor.errorMessage = nil } })
        ) {
            Button("OK") { editor.errorMessage = nil }
        } message: {
            Text(editor.errorMessage ?? "")
        }
        .background(DocumentNamer(name: editor.untitledName, editor: editor))
        .onAppear {
            editor.undoManager = undoManager
            editor.followDocument()
            // The attribute window is its own scene, so `@FocusedValue` cannot reach this editor
            // from it; this is how it follows whichever project is in front.
            ActiveEditor.shared.editor = editor
            UITestSupport.editorAppeared(editor)
            if !tourSeen {
                tourSeen = true
                editor.tourStep = 0
            }
            if let template = PendingTemplate.shared.template, editor.project.displayObjects.isEmpty,
                editor.project.inputs.isEmpty
            {
                PendingTemplate.shared.template = nil
                editor.apply(template)
            }
            Self.openFromLogbook(into: editor, openWindow: openWindow)
            // Where the playhead was left when the project was last open (#820), before the first
            // compile installs a picture to show it on.
            if editor.preview.compiled == nil, let fileURL {
                editor.preview.pendingSeek = UITestSupport.playheadMemory.time(for: fileURL)
            }
            editor.scheduleCompile()
        }
        .onChange(of: undoManager) { _, newValue in editor.undoManager = newValue }
        // What the status line says of a step the app took goes with that step's Undo and comes
        // back with its Redo; whatever else it says stays (#894).
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { note in
            guard let manager = note.object as? UndoManager, manager === editor.undoManager else { return }
            editor.statusFollowsUndo(isUndo: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { note in
            guard let manager = note.object as? UndoManager, manager === editor.undoManager else { return }
            editor.statusFollowsUndo(isUndo: false)
        }
        // Edit ▸ Delete, Cut, Copy and Paste where SwiftUI answers them, as `EditorEditResponder`
        // does where it does not (#893). The objects go onto the pasteboard after SwiftUI has done
        // with it, which writes what these return: nothing.
        .onDeleteCommand(perform: editor.canDeleteSelectedObject ? { editor.deleteSelectedObject() } : nil)
        .onCutCommand(perform: editor.canCopyObjects ? { Self.afterwards(editor.cutObjects) } : nil)
        .onCopyCommand(perform: editor.canCopyObjects ? { Self.afterwards(editor.copyObjects) } : nil)
        .onPasteCommand(
            of: [.onboardObjects], validator: { _ in editor.canPasteObjects ? true : nil },
            perform: { _ in editor.pasteObjects() }
        )
        // Where the playhead was left, for the next time the project opens (#820).
        .onChange(of: editor.isPlaying) { _, playing in if !playing { editor.rememberPlayhead() } }
        .onDisappear { editor.rememberPlayhead() }
        // Saved, or saved somewhere else: its sessions list it from now on (#667).
        .onChange(of: fileURL) {
            editor.recordProjectInLogbook()
            // Called by its file from now on, as the window's title is (#845).
            if fileURL != nil { editor.forgetDraftNameOnceFiled() }
        }
        // The mapping for all projects lives in preferences, not in this document, so no edit of
        // the project notices it change; without this an open project kept its old channels (#214).
        .onChange(of: globalMappings) { editor.scheduleCompile() }
        // Every map paints its channel in these colours (#561), so the preview follows a change.
        .onChange(of: mapColorRamp) { editor.scheduleCompile() }
    }

    /// A session opened from the logbook (#347, #394, #396): the template, its clips, then its
    /// data file into the fresh project, lined up as the Logbook has them; then what the
    /// request asked to see.
    @MainActor
    static func openFromLogbook(into editor: EditorModel, openWindow: OpenWindowAction) {
        guard let request = PendingLogbookOpen.shared.request, editor.project.inputs.isEmpty else { return }
        PendingLogbookOpen.shared.request = nil
        // Called as the Logbook lists the session until it is saved, not "Untitled" (#481).
        editor.nameAfterSession(ProjectNaming.projectName(title: request.entry.title, date: request.entry.date))
        if let template = request.template, editor.project.displayObjects.isEmpty { editor.apply(template) }
        // The clips and the file are one addition: what follows from the file is part of it (#867).
        editor.addingFiles {
            // They follow the Logbook's line-up from the start (#930).
            if !request.clips.isEmpty { editor.addClips(request.clips, ofSession: request.entry.id) }
            if let url = request.entry.resolveFile() { editor.addSessionData(at: url, entryID: request.entry.id) }
        }
        // Adding a data file selects it, for whoever added it by hand. Here nobody did: a first
        // project opened on Start position in file, Offset in project and Play speed (#668). With
        // nothing selected the inspector is the project's own.
        editor.showProjectInspector()
        switch request.then {
        case .coaching:
            // The Coaching window was reading the session; now it reads this project.
            CoachingTarget.shared.showFrontProject()
            openWindow(id: CoachingWindow.windowID)
        case .debrief: editor.showDebrief = true
        case nil: break
        }
    }

}

struct EditorToolbar: ToolbarContent {
    let editor: EditorModel
    @Environment(\.openWindow) private var openWindow

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                editor.addVideo()
            } label: {
                Label("Add Clip", systemImage: "video.badge.plus")
            }
            .help("Add a clip, or every file of one recording (⌘I)")
            .accessibilityIdentifier("toolbar.addVideo")
            Button {
                editor.addData()
            } label: {
                Label("Add Data", systemImage: "doc.badge.plus")
            }
            .help("Add a data file from a logger or phone app (⇧⌘D)")
            .accessibilityIdentifier("toolbar.addData")
            Menu {
                AddObjectMenuItems(editor: editor)
                Divider()
                Button("Image…") { editor.addImage() }
            } label: {
                Label(toolbarMenu: "Add Object", systemImage: "gauge.with.dots.needle.33percent")
            }
            .help("Add a gauge, map, timer, readout, text or image")
            // A toolbar menu is read by its symbol's name unless it is told otherwise (#153), and
            // again after SwiftUI updates it unless its symbol is told as well (#691).
            .accessibilityLabel("Add Object")
            .accessibilityIdentifier("toolbar.addObject")
            Menu {
                ForEach(LayoutPreset.allCases, id: \.self) { preset in
                    Button(preset.displayName) { editor.applyLayout(preset) }
                }
                Divider()
                Button("Add Segment at Playhead") { editor.addSegmentAtPlayhead() }
            } label: {
                Label(toolbarMenu: "Layout", systemImage: "rectangle.3.group")
            }
            .help("Arrange the cameras, or start a new segment at the playhead")
            .accessibilityLabel("Layout")
            .accessibilityIdentifier("toolbar.layout")
            .disabled(editor.project.videoInputs.isEmpty)
            Button {
                LineUpInLogbookButton.synchronize(editor, openWindow)
            } label: {
                Label("Sync", systemImage: "arrow.left.arrow.right")
            }
            .help(
                editor.isLinedUpInLogbook
                    ? "Line the clip up with its session in the Logbook (⌘Y)" : "Line the data up with the clip (⌘Y)"
            )
            .accessibilityIdentifier("toolbar.sync")
            .disabled(editor.project.dataInputs.isEmpty || editor.project.videoInputs.isEmpty)
            Button {
                editor.showExport = true
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export the finished video (⌘E)")
            .accessibilityIdentifier("toolbar.export")
            .disabled(editor.project.videoInputs.isEmpty || !editor.canExport)
        }
        // Last in the row (#280). It was at the far end, over the inspector it shows and hides;
        // under a title the buttons start at the leading edge, and one pushed to the far end by a
        // space gets no hover and no help tag, which is the fault this row was moved to mend (#707).
        ToolbarItem(placement: .primaryAction) {
            Button {
                editor.showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help(editor.showInspector ? "Hide the inspector (⌥⌘I)" : "Show the inspector (⌥⌘I)")
            .accessibilityLabel(editor.showInspector ? "Hide Inspector" : "Show Inspector")
            .accessibilityIdentifier("toolbar.inspector")
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// What the app last did on the user's behalf (chapters joined, sync applied, a file refused…).
/// Stays until replaced or dismissed; everything it has said is a click away (#112).
struct StatusLineView: View {
    @Bindable var editor: EditorModel

    var body: some View {
        if editor.statusMessage != nil || editor.showActivity {
            HStack(spacing: 8) {
                Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(true)
                // Four lines: a sentence that asks whether a file is the video's runs past two, and
                // its end, which says what to do, was the part cut (#894). Never `fixedSize`: a
                // height that must follow the wrapping made the editor's least height change with
                // its width, the split view measured it again in its own constraint pass, and AppKit
                // stopped the app.
                SelectableText(editor.statusMessage ?? "").font(.callout).lineLimit(4)
                    .help(editor.statusMessage ?? "")
                    .accessibilityIdentifier("status.message")
                Spacer()
                Button {
                    editor.showActivity.toggle()
                } label: {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Show everything the app has done in this video (⌥⌘L)")
                .accessibilityLabel("Show Activity")
                .accessibilityIdentifier("status.activity")
                .popover(isPresented: $editor.showActivity, arrowEdge: .top) { ActivityLogView(log: editor.activity) }
                Button {
                    editor.statusMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("Dismiss this message")
                .accessibilityLabel("Dismiss").accessibilityIdentifier("status.dismiss")
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.bar)
            .transition(.move(edge: .bottom))
        }
    }
}

/// A data file being read for the first time, with a spinner: a long file takes some seconds, and
/// until it is read the preview has nothing of it to show — the gauges stood empty on a black
/// picture with nothing to say why (#870). Laid over the foot of the timeline, so it never
/// changes the window's least height (#877).
struct DataReadingLine: View {
    let names: [String]

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(Self.words(names)).font(.callout).lineLimit(1).truncationMode(.middle)
                .help(Self.words(names))
                .accessibilityIdentifier("status.reading")
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .combine)
    }

    /// "Reading Sonoma.csv…", "Reading 2 data files…".
    static func words(_ names: [String]) -> String {
        names.count == 1 ? "Reading \(names[0])…" : "Reading \(names.count) data files…"
    }
}

/// The lines of Add Object, in the toolbar's menu and in the Video menu's: every template, the
/// delta bars on one line and the lights on another (`DisplayObject.templateMenu`).
struct AddObjectMenuItems: View {
    let editor: EditorModel?

    var body: some View {
        ForEach(DisplayObject.templateMenu) { entry in
            if entry.children.isEmpty {
                button(for: entry)
            } else {
                Menu(entry.title) { ForEach(entry.children) { button(for: $0) } }
            }
        }
    }

    @ViewBuilder private func button(for entry: DisplayObject.TemplateMenuEntry) -> some View {
        if let name = entry.template, let kind = DisplayObject.template(named: name) {
            Button(entry.title) { editor?.addObject(kind, from: name) }
                .disabled(kind.needsData && (editor?.project.dataInputs.isEmpty ?? true))
        }
    }
}
