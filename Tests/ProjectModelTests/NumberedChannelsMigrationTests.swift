import Foundation
import Testing

@testable import ProjectModel

/// #921 names the vehicle channels of a RaceChrono archive. A project saved before reads them by
/// the logger's numbers, as it did; what was saved outside a project follows them to their names.
@Suite("Numbered channels migration (#921)")
struct NumberedChannelsMigrationTests {
    func saved(schema: Int) throws -> Data {
        let settings = DataInputSettings(
            attributeMappings: AttributeMappingTable(["rpm": AttributeMapping(source: "canbus_10024")]))
        let project = Project(inputs: [
            Input(label: "data", source: MediaReference(path: "session.rcz"), kind: .data(settings))
        ])
        var root = try #require(JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = schema
        let text = try #require(String(bytes: JSONSerialization.data(withJSONObject: root), encoding: .utf8))
        // As a build that had never heard of the key wrote it.
        return Data(text.replacing("\"legacyNumberedChannels\":false,", with: "").utf8)
    }

    @Test func aProjectSavedAtSchema16ReadsTheNumbers() throws {
        let old = try saved(schema: 16)
        #expect(String(bytes: old, encoding: .utf8)?.contains("legacyNumberedChannels") == false)
        let opened = try Project.decode(old)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion >= 17)
        let settings = try #require(opened.dataInputs.first?.dataSettings)
        #expect(settings.legacyNumberedChannels)
        #expect(!settings.legacyGripTurnsAsRecorded, "only the step it missed")
        #expect(settings.attributeMappings["rpm"].source == "canbus_10024")
        // Saved again and opened, it stays as it was.
        #expect(try Project.decode(try opened.encoded()).dataInputs.first?.dataSettings?.legacyNumberedChannels == true)
    }

    @Test func aNewProjectReadsTheNames() throws {
        #expect(!DataInputSettings().legacyNumberedChannels)
        let opened = try Project.decode(try saved(schema: Project.currentSchemaVersion))
        #expect(opened.dataInputs.first?.dataSettings?.legacyNumberedChannels == false)
    }

    // MARK: - Objects from a template, a style or another project

    static let input = Input(
        label: "data", source: MediaReference(path: "session.rcz"), kind: .data(DataInputSettings()))

    static func channels(earlier: Bool = true) -> [InputID: [ChannelSummary]] {
        var rpm = ChannelSummary(identifier: "rpm", name: "rpm", unit: "rpm", minValue: 0, maxValue: 7000)
        if earlier { rpm.earlierIdentifiers = ["canbus:10024"] }
        let analog = ChannelSummary(identifier: "canbus:analog_1", name: "analog_1", minValue: 0, maxValue: 5)
        return [input.id: [rpm, analog]]
    }

    static func object(_ kind: DisplayObjectKind) -> DisplayObject {
        DisplayObject(label: "Object", inputID: input.id, frame: .full, kind: kind)
    }

    /// Every kind that names a channel, each naming the old one everywhere it can.
    static func kinds(_ channel: String) -> [DisplayObjectKind] {
        var gauge = GaugeParams.tachometer()
        gauge.channel = channel
        gauge.secondChannel = channel
        var graph = GraphParams(series: [GraphSeries(channel: channel)])
        graph.xChannel = channel
        var plot = GForceParams()
        plot.lateralChannel = channel
        plot.longitudinalChannel = channel
        var map = TrackMapParams()
        map.colorChannel = channel
        return [
            .speedometer(gauge), .tachometer(gauge), .gauge(gauge),
            .bar(BarParams(channel: channel)), .textData(TextDataParams(channel: channel, label: "")),
            .gear(GearParams(channel: channel)), .indicator(IndicatorParams(channel: channel)),
            .steeringWheel(SteeringWheelParams(channel: channel)), .graph(graph), .gForce(plot), .trackMap(map),
            .image(ImageObjectParams(rotationChannel: channel, opacityChannel: channel, flashChannel: channel)),
        ]
    }

    @Test func objectsFollowTheChannelToItsName() throws {
        var project = Project(inputs: [Self.input], displayObjects: Self.kinds("canbus:10024").map(Self.object))
        let count = project.displayObjects.count
        // Every mention of the old name in the document, and nothing else.
        let renamed = try #require(String(bytes: try project.encoded(), encoding: .utf8))
            .replacing("canbus:10024", with: "rpm")
        #expect(project.objectsWithoutData(Self.channels()).count > 5, "before, none has the channel it names")
        #expect(project.followRenamedChannels(Self.channels()).count == count)
        #expect(try Project.decode(Data(renamed.utf8)) == project)
        #expect(project.objectsWithoutData(Self.channels()).isEmpty)
        #expect(project.followRenamedChannels(Self.channels()).isEmpty, "once")
    }

    /// An image object's own input is its picture; its channels are the first data input's.
    @Test func anImageFollowsTheChannelsOfTheDataItReads() {
        let picture = Input(
            label: "needle", source: MediaReference(path: "needle.png"), kind: .image(ImageInputSettings()))
        func image(_ params: ImageObjectParams) -> DisplayObject {
            DisplayObject(label: "Needle", inputID: picture.id, frame: .full, kind: .image(params))
        }
        let old = ImageObjectParams(
            rotationChannel: "canbus:10024", degreesPerUnit: 0.03, opacityChannel: "canbus:10024",
            flashChannel: "canbus:10024", flashThreshold: 6500)
        let still = image(ImageObjectParams(rotation: 12))
        var project = Project(inputs: [picture, Self.input], displayObjects: [image(old), still])
        #expect(project.followRenamedChannels(Self.channels()) == ["Needle"], "the still one is not reported")
        #expect(
            project.displayObjects[0].kind
                == .image(
                    ImageObjectParams(
                        rotationChannel: "rpm", degreesPerUnit: 0.03, opacityChannel: "rpm", flashChannel: "rpm",
                        flashThreshold: 6500)))
        #expect(project.displayObjects[1] == still)
    }

    /// Loading the data does it, before a light is given whatever channel the data suggests.
    @Test func bindingATemplatesObjectsMovesThem() {
        let light = IndicatorParams(channel: "canbus:10024")
        var project = Project(inputs: [Self.input], displayObjects: [Self.object(.indicator(light))])
        #expect(project.bindEmptyChannels(Self.channels()) == ["Object"])
        guard case .indicator(let bound) = project.displayObjects[0].kind else {
            Issue.record("no longer a light")
            return
        }
        #expect(bound.channel == "rpm" && bound.threshold == light.threshold)
    }

    /// A project saved before is offered the numbers, and its objects go on naming them.
    @Test func dataReadByNumberMovesNothing() {
        let numbered = [Self.input.id: [ChannelSummary(identifier: "canbus:10024", name: "canbus_10024")]]
        var project = Project(inputs: [Self.input], displayObjects: Self.kinds("canbus:10024").map(Self.object))
        let before = project
        #expect(project.followRenamedChannels(numbered).isEmpty && project == before)
        #expect(project.followRenamedChannels(Self.channels(earlier: false)).isEmpty && project == before)
    }

    /// An object copied from a project that reads the numbers into one that has the names.
    @Test func aPastedObjectFollowsTheChannelToo() {
        let source = Project(
            inputs: [Self.input],
            displayObjects: [Self.object(.indicator(IndicatorParams(channel: "canbus:10024", threshold: 6500)))])
        let copied = CopiedObjects(
            Set(source.displayObjects.map(\.id)), from: source, source: UUID(), resolve: { URL(filePath: $0.path) })
        var project = Project(inputs: [Self.input])
        project.paste(copied, into: PasteDestination(editor: UUID(), channels: Self.channels()))
        guard case .indicator(let light) = project.displayObjects.first?.kind else {
            Issue.record("no light was pasted")
            return
        }
        #expect(light.channel == "rpm" && light.threshold == 6500, "not given up for another channel")
    }
}
