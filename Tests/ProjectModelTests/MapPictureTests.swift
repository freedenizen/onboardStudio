import Foundation
import Testing

@testable import ProjectModel

/// #919: a track map is offered no Apple Maps picture, and one saved with a picture keeps it.
@Suite("Map pictures (#919)")
struct MapPictureTests {
    static let pictures: [MapBackgroundStyle] = [.standard, .satellite, .hybrid]

    static func map(_ background: MapBackgroundStyle, label: String = "Map") -> DisplayObject {
        DisplayObject(
            label: label, inputID: nil, frame: .full, kind: .trackMap(TrackMapParams(background: background)))
    }

    static func background(_ object: DisplayObject?) -> MapBackgroundStyle? {
        guard case .trackMap(let params) = object?.kind else { return nil }
        return params.background
    }

    @Test func noPictureIsOffered() {
        #expect(MapBackgroundStyle.offered == [.none])
        #expect(TrackMapParams().background == .none)
    }

    @Test func noBuiltInTemplateHasAPicture() {
        for template in ProjectTemplate.builtIn {
            #expect(
                template.displayObjects.allSatisfy { [nil, MapBackgroundStyle.none].contains(Self.background($0)) })
        }
    }

    /// The names in saved files: renaming a case would lose the picture of every project that has it.
    @Test(arguments: [("standard", MapBackgroundStyle.standard), ("satellite", .satellite), ("hybrid", .hybrid)])
    func aSavedProjectKeepsItsPicture(name: String, style: MapBackgroundStyle) throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/map-picture.onboardproj/project.json")
        let json = try String(contentsOf: fixture, encoding: .utf8)
            .replacingOccurrences(of: #""background" : "satellite""#, with: #""background" : "\#(name)""#)
        let package = FileWrapper(directoryWithFileWrappers: [
            "project.json": FileWrapper(regularFileWithContents: Data(json.utf8))
        ])
        let project = try ProjectPackage.read(package)
        #expect(Self.background(project.displayObjects.last) == style)
        #expect(project.trackMapsWithPicture.map(\.label) == ["Map"])

        let saved = try ProjectPackage.write(project)
        let written = try #require(saved.fileWrappers?["project.json"]?.regularFileContents)
        #expect(String(bytes: written, encoding: .utf8)?.contains(#""background" : "\#(name)""#) == true)
        #expect(Self.background(try ProjectPackage.read(saved).displayObjects.last) == style)
    }

    /// A template the user saved with a picture brings it along, as a saved project does.
    @Test(arguments: pictures)
    func aSavedTemplateKeepsItsPicture(style: MapBackgroundStyle) throws {
        var project = Project()
        project.displayObjects = [Self.map(style)]
        let template = try ProjectTemplate(data: ProjectTemplate(name: "Mine", project: project).data())
        #expect(Self.background(template.displayObjects.first) == style)
    }

    /// A style gives a map its look and neither adds a picture nor takes one away.
    @Test(arguments: pictures)
    func aStyleLeavesTheMapsPictureAsItIs(picture: MapBackgroundStyle) throws {
        func style(of background: MapBackgroundStyle) throws -> ObjectStyle {
            let look = TrackMapParams(lineWidth: 9, background: background)
            let source = DisplayObject(label: "Source", inputID: nil, frame: .full, kind: .trackMap(look))
            return try ObjectStyle(data: ObjectStyle(object: source).data())
        }
        func lineWidth(_ object: DisplayObject) -> Double? {
            guard case .trackMap(let params) = object.kind else { return nil }
            return params.lineWidth
        }
        var plain = Self.map(.none)
        try style(of: picture).apply(to: &plain)
        #expect(Self.background(plain) == MapBackgroundStyle.none)
        #expect(lineWidth(plain) == 9, "the rest of the look is applied")

        var pictured = Self.map(picture)
        try style(of: .none).apply(to: &pictured)
        #expect(Self.background(pictured) == picture)
        #expect(lineWidth(pictured) == 9)

        // Nothing selected: the style makes a new map, which has no picture either.
        let made = try style(of: picture).makeObject(inputID: InputID())
        #expect(Self.background(made) == MapBackgroundStyle.none)
        #expect(made.inputID != nil && lineWidth(made) == 9)

        // Another kind of object that becomes a map had none to keep.
        var plot = DisplayObject(label: "G", inputID: nil, frame: .full, kind: .gForce(GForceParams()))
        try style(of: picture).apply(to: &plot)
        #expect(Self.background(plot) == MapBackgroundStyle.none)
    }

    @Test func onlyMapsWithAPictureAreNamed() {
        var project = Project()
        project.displayObjects = [Self.map(.none, label: "Plain"), Self.map(.hybrid, label: "Pictured")]
        #expect(project.trackMapsWithPicture.map(\.label) == ["Pictured"])
    }
}
