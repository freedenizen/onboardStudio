import AppKit
import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// The editor's views in a window that is not seen, for what AppKit makes of their sizes (#935): on macOS 27 it stopped
/// the app when the column's least size changed as a data file was split. The projects name files that are not there.
@MainActor
@Suite("The least size of the editor's column (#935)", .serialized)
struct EditorColumnTests {
    init() throws { try AppTestSupport.isolate() }

    private static let clip = Input(
        label: "clip", source: MediaReference(path: "/nowhere/clip.mp4"), kind: .video(VideoInputSettings()))
    private static let data = Input(
        label: "data", source: MediaReference(path: "/nowhere/data.csv"), kind: .data(DataInputSettings()))
    private static let long = String(repeating: "Something the status line has to say. ", count: 12)

    private static func editor(_ change: (inout Project) -> Void = { _ in }) -> EditorModel {
        var project = Project()
        change(&project)
        return EditorModel(document: ProjectDocument(project: project), fileURL: nil)
    }

    /// The question of an old video, with the longest title and more to say than it has lines for.
    private static func questionBar(@ViewBuilder buttons: () -> some View) -> some View {
        PromptBar(
            symbol: "questionmark.circle.fill", title: ProcessingWording.questionTitle("a data file.csv", parts: 2),
            detail: long, identifier: "test", close: .init(name: "", help: "", identifier: "", action: {}),
            wordsWidth: 560, detailLines: 6, buttons: buttons)
    }

    /// `view` in a window of `size`, with preferences of its own.
    private static func window(_ view: some View, _ size: CGSize) throws -> NSWindow {
        let preferences = try #require(UserDefaults(suiteName: "EditorColumnTests"))
        preferences.removePersistentDomain(forName: "EditorColumnTests")
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: -9_000, y: -9_000), size: size),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentViewController = NSHostingController(rootView: view.defaultAppStorage(preferences))
        window.setContentSize(size)
        window.orderBack(nil)
        return window
    }

    /// Long enough for the window's own display passes, which are where AppKit gave up.
    private static func settle(_ window: NSWindow) async throws {
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
    }

    /// The least height of `view` once it has been laid out at `width`.
    private static func least(_ view: some View, at width: CGFloat) async throws -> CGSize {
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        defer { window.close() }
        window.setContentSize(CGSize(width: width, height: 900))
        try await settle(window)
        return CGSize(
            width: host.sizeThatFits(in: .zero).width,
            height: host.sizeThatFits(in: CGSize(width: width, height: 0)).height)
    }

    /// Everything that comes and goes at once, with either layout of the bar: nothing is cut off in the smallest window.
    @Test(arguments: [CGFloat(600), 1_300])
    func thereIsRoomForEveryRowAtTheLeastSize(width: CGFloat) async throws {
        func everything(_ project: inout Project) {
            project.inputs = [Self.clip, Self.data]
            project.timeline.addSegment(at: 1, label: "Split")
            project.retimes = [Retime(start: 0, kind: .speed(end: 1, rate: 0.5))]
        }
        let editor = Self.editor(everything)
        editor.statusMessage = Self.long
        let some = try await Self.least(EditorColumnContent(editor: Self.editor()), at: width)
        let all = try await Self.least(EditorColumnContent(editor: editor), at: width)
        #expect(all.height > some.height + 100, "The rows are not all there")
        #expect(all.width <= EditorColumn.leastSize.width && all.height <= EditorColumn.leastSize.height)

        // The question of an old video (#935) stands where the next step does.
        let step = try await Self.least(NextStepBar(editor: editor), at: width)
        let question = try await Self.least(Self.questionBar { Button("Use the Logbook’s") {} }, at: width)
        #expect(step.height > 0 && all.height - step.height + question.height <= EditorColumn.leastSize.height)

        let framing = Self.editor(everything)
        framing.statusMessage = Self.long
        framing.pictureTool = .frame
        let tool = try await Self.least(EditorColumnContent(editor: framing), at: width)
        #expect(tool.width <= EditorColumn.leastSize.width && tool.height <= EditorColumn.leastSize.height)
    }

    /// With every row there, the column is no taller than the smallest window: the bar above the preview gives way, not
    /// the lanes and the status line at the foot.
    @Test func nothingIsCutOffInTheSmallestWindow() async throws {
        let editor = Self.editor { project in
            project.inputs = [Self.clip, Self.data]
            project.timeline.addSegment(at: 1, label: "Split")
        }
        editor.statusMessage = Self.long
        for width in [CGFloat(480), 600, 1_300] {
            let size = CGSize(width: width, height: EditorColumn.leastSize.height)
            let host = NSHostingController(rootView: EditorColumnContent(editor: editor))
            let window = NSWindow(contentViewController: host)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            defer { window.close() }
            window.setContentSize(size)
            try await Self.settle(window)
            let taken = host.sizeThatFits(in: size)
            #expect(taken.height <= size.height, "At \(width) points wide it takes \(taken.height)")
        }
    }

    /// A data file split in the editor on the screen CI has, 1,024 points wide: a lane, the segment lane and the status
    /// line arrive in one pass, and the window's least size is what it was.
    @Test func splittingAFileLeavesTheWindowsLeastSize() async throws {
        let editor = Self.editor { $0.inputs = [Self.clip, Self.data] }
        let window = try Self.window(EditorSplit(editor: editor), CGSize(width: 1_024, height: 590))
        defer { window.close() }
        try await Self.settle(window)
        let (before, frame) = (window.contentMinSize, window.frame)
        #expect(before.height >= EditorColumn.leastSize.height && before.width <= 1_024)

        editor.edit("Split Data") { project in
            var second = Self.data
            (second.id, second.label) = (InputID(), "data 2")
            project.inputs.append(second)
            project.timeline.addSegment(at: 1, label: "Split")
        }
        editor.statusMessage = Self.long
        try await Self.settle(window)
        #expect(editor.project.dataInputs.count == 2 && window.contentMinSize == before)

        editor.statusMessage = nil
        editor.pictureTool = .frame
        try await Self.settle(window)
        #expect(window.contentMinSize == before)
        #expect(window.frame == frame)
    }

    /// Where the bar's first button has been put, each time it moved.
    private final class Places { var all: [CGFloat] = [] }

    /// The bar in a split view, a point at a time over the width where its buttons go beneath the words. It settles in
    /// one layout at each, and has one change of layout over them all: the choice does not move the width it was made
    /// from.
    @Test func theBarKeepsTheLayoutItChooses() async throws {
        let places = Places()
        let bar = Self.questionBar {
            Button("Use the Logbook’s") {}
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .global).minX
                } action: {
                    places.all.append($0)
                }
            Button("Save to the Session") {}
        }
        #expect(try await Self.least(bar, at: 1_300).width <= EditorColumn.leastSize.width)
        #expect(try await Self.least(bar, at: 600).width <= EditorColumn.leastSize.width)

        let window = try Self.window(
            HSplitView {
                bar.frame(minWidth: 480).layoutPriority(1)
                Color.clear.frame(minWidth: 280, idealWidth: 300, maxWidth: 460)
            }, CGSize(width: 1_024, height: 300))
        defer { window.close() }
        var beside: [Bool] = []
        for width in [1_024] + Array(1_120...1_260) + [1_500] {
            window.setContentSize(CGSize(width: Double(width), height: 300))
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
            window.layoutIfNeeded()
            let settled = places.all.count
            for _ in 0..<3 {
                window.contentView?.needsLayout = true
                window.contentView?.needsUpdateConstraints = true
                window.layoutIfNeeded()
            }
            #expect(places.all.count == settled, "It changes its mind at \(width)")
            beside.append(try #require(places.all.last) > 200)
        }
        // Beneath up to some width, and beside from there on.
        #expect(beside.first == false && beside.last == true)
        #expect(zip(beside, beside.dropFirst()).count { $0 != $1 } == 1)
    }
}
