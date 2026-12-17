import Foundation
import Testing

@testable import ProjectModel

/// Edit ▸ Copy, Cut, Paste and Duplicate of display objects (#893).
@Suite struct CopiedObjectsTests {
    static let editor = UUID()
    static let other = UUID()
    static let frame = UnitRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1)

    static func data(_ name: String = "log") -> Input {
        Input(label: name, source: MediaReference(path: "\(name).csv"), kind: .data(DataInputSettings()))
    }

    static func channels(_ names: [String]) -> [ChannelSummary] {
        names.map { ChannelSummary(identifier: $0, name: $0, unit: "", minValue: 0, maxValue: 1) }
    }

    static func object(
        _ label: String, _ kind: DisplayObjectKind, input: InputID? = nil, frame: UnitRect = frame
    ) -> DisplayObject {
        DisplayObject(label: label, inputID: input, frame: frame, kind: kind)
    }

    static func copy(_ ids: Set<DisplayObjectID>, from project: Project, source: UUID = editor) -> CopiedObjects {
        let base = URL(fileURLWithPath: "/Source", isDirectory: true)
        return CopiedObjects(ids, from: project, source: source) { $0.resolved(relativeTo: base) }
    }

    /// Copies `ids` from `project` and pastes them back into it, returning what was pasted.
    static func duplicate(_ ids: Set<DisplayObjectID>, in project: inout Project) -> [DisplayObject] {
        let copied = copy(ids, from: project)
        return objects(project.paste(copied, into: PasteDestination(editor: editor)), in: project)
    }

    static func objects(_ ids: [DisplayObjectID], in project: Project) -> [DisplayObject] {
        ids.compactMap(project.displayObject)
    }

    // MARK: - Into the same project

    @Test func aPasteIsAFreshUnlockedObjectSteppedOffTheOriginal() throws {
        let input = Self.data()
        var original = Self.object("RPM", .tachometer(.tachometer()), input: input.id)
        original.isLocked = true
        original.typeface = Typeface(family: "Menlo", face: "Regular")
        original.textScale = 1.5
        original.opacity = 0.6
        var project = Project(inputs: [input], displayObjects: [original])
        let ids = project.paste(Self.copy([original.id], from: project), into: PasteDestination(editor: Self.editor))
        let pasted = try #require(Self.objects(ids, in: project).first)
        #expect(pasted.id != original.id)
        #expect(project.displayObjects.last?.id == pasted.id, "on top of the stack")
        #expect(pasted.label == "RPM")
        #expect(!pasted.isLocked)
        #expect(pasted.kind == original.kind)
        #expect(pasted.inputID == input.id)
        #expect((pasted.opacity, pasted.typeface, pasted.textScale) == (0.6, original.typeface, 1.5))
        #expect(pasted.frame.x == Self.frame.x + Project.pasteStep)
        #expect(pasted.frame.y == Self.frame.y + Project.pasteStep)
        #expect(pasted.frame.width == Self.frame.width)
    }

    @Test func aSecondPasteCascadesRatherThanStacking() throws {
        let original = Self.object("Text", .text(TextParams()))
        var project = Project(displayObjects: [original])
        let copied = Self.copy([original.id], from: project)
        let destination = PasteDestination(editor: Self.editor)
        let first = try #require(Self.objects(project.paste(copied, into: destination), in: project).first)
        let second = try #require(Self.objects(project.paste(copied, into: destination), in: project).first)
        #expect(abs(second.frame.x - (first.frame.x + Project.pasteStep)) < 1e-9)
        #expect(abs(second.frame.y - (first.frame.y + Project.pasteStep)) < 1e-9)
    }

    @Test func aPasteWhereNothingSitsKeepsItsPlace() throws {
        let original = Self.object("Text", .text(TextParams()))
        let copied = Self.copy([original.id], from: Project(displayObjects: [original]))
        var empty = Project()
        let ids = empty.paste(copied, into: .init(editor: Self.editor))
        #expect(Self.objects(ids, in: empty).first?.frame == Self.frame)
    }

    @Test func aPasteStaysInsideTheFrame() throws {
        let corner = UnitRect(x: 0.79, y: 0.85, width: 0.2, height: 0.1)
        let original = Self.object("Text", .text(TextParams()), frame: corner)
        var project = Project(displayObjects: [original])
        let copied = Self.copy([original.id], from: project)
        for _ in 0..<3 { project.paste(copied, into: .init(editor: Self.editor)) }
        for object in project.displayObjects {
            #expect(object.frame.x + object.frame.width <= 1 + 1e-9)
            #expect(object.frame.y + object.frame.height <= 1 + 1e-9)
        }
        #expect(project.displayObjects.count == 4)
    }

    @Test func severalObjectsMoveTogether() throws {
        let a = Self.object("A", .text(TextParams()))
        let b = Self.object("B", .text(TextParams()), frame: UnitRect(x: 0.5, y: 0.6, width: 0.1, height: 0.1))
        var project = Project(displayObjects: [a, b])
        let ids = project.paste(Self.copy([a.id, b.id], from: project), into: .init(editor: Self.editor))
        let pasted = Self.objects(ids, in: project)
        #expect(pasted.map(\.label) == ["A", "B"], "in their draw order")
        let dx = pasted.map(\.frame.x).enumerated().map { $0.element - [a, b][$0.offset].frame.x }
        #expect(abs(dx[0] - dx[1]) < 1e-9)
        #expect(dx[0] > 0)
    }

    @Test func theSegmentsChangeTheDuplicateAsTheyChangeTheOriginal() throws {
        let original = Self.object("Speed", .text(TextParams()))
        let segment = Segment(
            start: 10, overrides: [original.id: ObjectOverride(isVisible: false, frame: Self.frame)])
        var project = Project(displayObjects: [original], timeline: Timeline(segments: [segment]))
        let id = try #require(Self.duplicate([original.id], in: &project).first?.id)
        let override = try #require(project.timeline.segments[0].overrides[id])
        #expect(override.isVisible == false)
        #expect(override.frame?.x == Self.frame.x + Project.pasteStep, "moved with the object")
        #expect(project.timeline.segments[0].overrides[original.id] != nil, "the original keeps its own")
    }

    @Test func theVideoPictureIsNotCopied() {
        let video = Self.object("Camera", .video(VideoObjectParams()), frame: .full)
        let project = Project(displayObjects: [video])
        #expect(!CopiedObjects.canCopy([video.id], from: project))
        #expect(Self.copy([video.id], from: project).objects.isEmpty)
    }

    // MARK: - Groups

    @Test func aWholeGroupBecomesANewGroup() throws {
        let group = ObjectGroupID()
        var a = Self.object("A", .text(TextParams()))
        var b = Self.object("B", .text(TextParams()))
        a.groupID = group
        b.groupID = group
        var project = Project(displayObjects: [a, b])
        let pasted = Self.duplicate([a.id, b.id], in: &project)
        let groups = Set(pasted.map(\.groupID))
        #expect(groups.count == 1)
        let made = try #require(groups.first.flatMap { $0 })
        #expect(made != group)
    }

    @Test func aLoneMemberComesUngrouped() throws {
        let group = ObjectGroupID()
        var a = Self.object("A", .text(TextParams()))
        var b = Self.object("B", .text(TextParams()))
        a.groupID = group
        b.groupID = group
        var project = Project(displayObjects: [a, b])
        let pasted = Self.duplicate([a.id], in: &project)
        #expect(pasted.first?.groupID == nil)
    }

    @Test func twoGroupsStayTwo() throws {
        let (first, second) = (ObjectGroupID(), ObjectGroupID())
        var objects = (0..<4).map { Self.object("\($0)", .text(TextParams())) }
        objects[0].groupID = first
        objects[1].groupID = first
        objects[2].groupID = second
        objects[3].groupID = second
        var project = Project(displayObjects: objects)
        let pasted = Self.duplicate(Set(objects.map(\.id)), in: &project)
        #expect(pasted[0].groupID == pasted[1].groupID)
        #expect(pasted[2].groupID == pasted[3].groupID)
        #expect(pasted[0].groupID != pasted[2].groupID)
        #expect(![first, second].contains(try #require(pasted[0].groupID)))
    }

    // MARK: - Into another project

    @Test func anotherProjectsDataTakesTheObject() throws {
        let source = Self.data("source")
        let gauge = Self.object("RPM", .tachometer(.tachometer()), input: source.id)
        let copied = Self.copy([gauge.id], from: Project(inputs: [source], displayObjects: [gauge]))
        let target = Self.data("target")
        var project = Project(inputs: [target])
        let ids = project.paste(
            copied, into: PasteDestination(editor: Self.other, channels: [target.id: Self.channels(["rpm"])]))
        let pasted = try #require(Self.objects(ids, in: project).first)
        #expect(pasted.inputID == target.id)
        #expect(pasted.kind.gaugeParams?.channel == "rpm", "a channel the data has is kept")
    }

    @Test func aChannelTheOtherDataHasNotGotIsBoundAsATemplatesIs() throws {
        let source = Self.data("source")
        let light = Self.object("ABS", .indicator(IndicatorParams(channel: "ABS_Active_Logger_A")), input: source.id)
        let copied = Self.copy([light.id], from: Project(inputs: [source], displayObjects: [light]))
        let target = Self.data("target")
        var project = Project(inputs: [target])
        let ids = project.paste(
            copied, into: PasteDestination(editor: Self.other, channels: [target.id: Self.channels(["abs", "rpm"])]))
        guard case .indicator(let params) = try #require(Self.objects(ids, in: project).first).kind else {
            Issue.record("not a light")
            return
        }
        #expect(params.channel == "abs")
    }

    @Test func aChannelTheOtherDataHasIsKept() throws {
        let source = Self.data("source")
        let light = Self.object("Brake", .indicator(IndicatorParams(channel: "brakeLight")), input: source.id)
        let copied = Self.copy([light.id], from: Project(inputs: [source], displayObjects: [light]))
        let target = Self.data("target")
        var project = Project(inputs: [target])
        let ids = project.paste(
            copied,
            into: PasteDestination(editor: Self.other, channels: [target.id: Self.channels(["abs", "brakeLight"])]))
        guard case .indicator(let params) = try #require(Self.objects(ids, in: project).first).kind else {
            Issue.record("not a light")
            return
        }
        #expect(params.channel == "brakeLight")
    }

    @Test func intoTheSameProjectAChannelIsKeptAsItIs() throws {
        let input = Self.data()
        let light = Self.object("ABS", .indicator(IndicatorParams(channel: "ABS_Active_Logger_A")), input: input.id)
        var project = Project(inputs: [input], displayObjects: [light])
        let ids = project.paste(
            Self.copy([light.id], from: project),
            into: PasteDestination(editor: Self.editor, channels: [input.id: Self.channels(["abs"])]))
        #expect(Self.objects(ids, in: project).first?.kind == light.kind)
    }

    @Test func anotherProjectsSegmentsAreNotTheseAndTheirChangesAreDropped() throws {
        let original = Self.object("Speed", .text(TextParams()))
        let segment = Segment(start: 10, overrides: [original.id: ObjectOverride(isVisible: false)])
        let copied = Self.copy(
            [original.id], from: Project(displayObjects: [original], timeline: Timeline(segments: [segment])))
        var project = Project(timeline: Timeline(segments: [segment]))
        let ids = project.paste(copied, into: .init(editor: Self.other))
        #expect(project.timeline.segments[0].overrides[ids[0]] == nil)
    }

    @Test func anImageComesWithItsFile() throws {
        let image = Input(label: "logo", source: MediaReference(path: "logo.png"), kind: .image(ImageInputSettings()))
        let object = Self.object("Logo", .image(ImageObjectParams()), input: image.id)
        let copied = Self.copy([object.id], from: Project(inputs: [image], displayObjects: [object]))
        #expect(copied.images.first?.source.path == "/Source/logo.png")

        var project = Project()
        let destination = PasteDestination(
            editor: Self.other, fileURL: URL(fileURLWithPath: "/Elsewhere/Project.onboardproj"))
        let ids = project.paste(copied, into: destination)
        let added = try #require(project.inputs.first)
        #expect(added.kind.isImage)
        #expect(added.id != image.id)
        #expect(added.source.path == "/Source/logo.png")
        #expect(Self.objects(ids, in: project).first?.inputID == added.id)

        // A second paste finds the file the first added.
        let again = project.paste(copied, into: destination)
        #expect(project.inputs.count == 1)
        #expect(Self.objects(again, in: project).first?.inputID == added.id)
    }

    // MARK: - The pasteboard

    @Test func thePayloadRoundTrips() throws {
        let input = Self.data()
        let object = Self.object("RPM", .tachometer(.tachometer()), input: input.id)
        let segment = Segment(start: 5, overrides: [object.id: ObjectOverride(opacity: 0.5)])
        let copied = Self.copy(
            [object.id],
            from: Project(inputs: [input], displayObjects: [object], timeline: Timeline(segments: [segment])))
        #expect(CopiedObjects(data: try copied.data()) == copied)
    }

    @Test func aPayloadFromANewerBuildIsRefusedQuietly() throws {
        let object = Self.object("Text", .text(TextParams()))
        var copied = Self.copy([object.id], from: Project(displayObjects: [object]))
        copied.formatVersion = CopiedObjects.formatVersion + 1
        #expect(CopiedObjects(data: try copied.data()) == nil)
        copied.formatVersion = CopiedObjects.formatVersion
        copied.schemaVersion = Project.currentSchemaVersion + 1
        #expect(CopiedObjects(data: try copied.data()) == nil)
        #expect(CopiedObjects(data: Data("{\"kind\":\"shape\"}".utf8)) == nil)
    }

    @Test func cutTakesOnlyWhatIsNotLocked() {
        let free = Self.object("Free", .text(TextParams()))
        var locked = Self.object("Locked", .text(TextParams()))
        locked.isLocked = true
        let project = Project(displayObjects: [free, locked])
        #expect(project.removableObjects([free.id, locked.id]) == [free.id])
        #expect(project.removableObjects([locked.id]).isEmpty)
    }
}
