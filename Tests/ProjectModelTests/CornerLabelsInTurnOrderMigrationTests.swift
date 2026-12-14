import Foundation
import Testing

@testable import ProjectModel

/// #862 keeps each corner's number on a track map by its own bend, where #819 placed them in turn
/// order and a neighbour's longer name could push one across another stretch of the line. A map
/// saved before keeps the places it drew: in a project, a template or a style.
@Suite("Corner labels in turn order migration (#862)")
struct CornerLabelsInTurnOrderMigrationTests {
    let map = DisplayObject(
        label: "Map", inputID: nil, frame: .full, kind: .trackMap(TrackMapParams(showCornerNumbers: true)))

    /// `data` as the build before #862 wrote it: at `version`, without the new key.
    func saved(before data: Data, versionKey: String, version: Int) throws -> Data {
        func strip(_ value: Any) -> Any {
            if var dictionary = value as? [String: Any] {
                dictionary["legacyCornerLabelsInTurnOrder"] = nil
                return dictionary.mapValues(strip)
            }
            if let array = value as? [Any] { return array.map(strip) }
            return value
        }
        var root = try #require(strip(try JSONSerialization.jsonObject(with: data)) as? [String: Any])
        root[versionKey] = version
        return try JSONSerialization.data(withJSONObject: root)
    }

    func mapParams(_ kind: DisplayObjectKind?) -> TrackMapParams? {
        guard case .trackMap(let params) = kind else { return nil }
        return params
    }

    @Test func aProjectSavedAtSchema15KeepsItsNumbersInTurnOrder() throws {
        let project = Project(displayObjects: [map])
        let old = try saved(before: try project.encoded(), versionKey: "schemaVersion", version: 15)
        let opened = try Project.decode(old)
        #expect(opened.schemaVersion == Project.currentSchemaVersion && Project.currentSchemaVersion == 16)
        let params = try #require(mapParams(opened.displayObjects.first?.kind))
        #expect(params.legacyCornerLabelsInTurnOrder)
        #expect(!params.legacyCornerLabelsOnApex, "schema 13 already put numbers beside the line")
        // Saved again and opened, it stays as it was.
        let again = try Project.decode(try opened.encoded())
        #expect(mapParams(again.displayObjects.first?.kind)?.legacyCornerLabelsInTurnOrder == true)
    }

    @Test func aProjectSavedBefore819KeepsBothFlags() throws {
        let old = try saved(
            before: try Project(displayObjects: [map]).encoded(), versionKey: "schemaVersion", version: 12)
        let params = try #require(mapParams(try Project.decode(old).displayObjects.first?.kind))
        #expect(params.legacyCornerLabelsOnApex && params.legacyCornerLabelsInTurnOrder)
    }

    @Test func aProjectMadeSinceKeepsEachNumberByItsBend() throws {
        #expect(!TrackMapParams().legacyCornerLabelsInTurnOrder)
        let data = try Project(displayObjects: [map]).encoded()
        #expect(
            String(data: data, encoding: .utf8)?.contains("legacyCornerLabelsInTurnOrder") == true, "always written")
        let opened = try Project.decode(data)
        #expect(mapParams(opened.displayObjects.first?.kind)?.legacyCornerLabelsInTurnOrder == false)
    }

    @Test func anOldTemplateAndStyleKeepThemInTurnOrderToo() throws {
        let template = ProjectTemplate(name: "Mine", project: Project(displayObjects: [map]))
        let oldTemplate = try saved(before: try template.data(), versionKey: "formatVersion", version: 4)
        let openedTemplate = try ProjectTemplate(data: oldTemplate)
        #expect(openedTemplate.formatVersion == ProjectTemplate.formatVersion && ProjectTemplate.formatVersion == 5)
        #expect(mapParams(openedTemplate.displayObjects.first?.kind)?.legacyCornerLabelsInTurnOrder == true)
        let newTemplate = try ProjectTemplate(data: try template.data())
        #expect(mapParams(newTemplate.displayObjects.first?.kind)?.legacyCornerLabelsInTurnOrder == false)

        let style = ObjectStyle(object: map)
        let oldStyle = try saved(before: try style.data(), versionKey: "formatVersion", version: 4)
        #expect(ObjectStyle.formatVersion == 5)
        #expect(mapParams(try ObjectStyle(data: oldStyle).kind)?.legacyCornerLabelsInTurnOrder == true)
        #expect(mapParams(try ObjectStyle(data: try style.data()).kind)?.legacyCornerLabelsInTurnOrder == false)
    }

    @Test func onlyTrackMapsAreTouched() {
        var bar = DisplayObjectKind.bar(BarParams(channel: "speed"))
        let before = bar
        bar.pinCornerLabelsInTurnOrder()
        #expect(bar == before)
    }
}
