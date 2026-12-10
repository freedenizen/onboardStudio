import Foundation
import Testing

@testable import ProjectModel

/// #819 puts each corner's number on a track map beside the line, clear of the other numbers,
/// where it was centred on the apex. A map saved before keeps the numbers where it drew them:
/// in a project, a template or a style.
@Suite("Corner labels migration (#819)")
struct CornerLabelsMigrationTests {
    let map = DisplayObject(
        label: "Map", inputID: nil, frame: .full, kind: .trackMap(TrackMapParams(showCornerNumbers: true)))

    /// `data` as the build before #819 wrote it: at `version`, without the new key.
    func saved(before data: Data, versionKey: String, version: Int) throws -> Data {
        func strip(_ value: Any) -> Any {
            if var dictionary = value as? [String: Any] {
                dictionary["legacyCornerLabelsOnApex"] = nil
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

    @Test func aProjectSavedAtSchema12KeepsItsNumbersOnTheApex() throws {
        let project = Project(displayObjects: [map])
        let old = try saved(before: try project.encoded(), versionKey: "schemaVersion", version: 12)
        let opened = try Project.decode(old)
        #expect(opened.schemaVersion == Project.currentSchemaVersion)
        #expect(mapParams(opened.displayObjects.first?.kind)?.legacyCornerLabelsOnApex == true)
        // Saved again and opened, it stays as it was.
        let again = try Project.decode(try opened.encoded())
        #expect(mapParams(again.displayObjects.first?.kind)?.legacyCornerLabelsOnApex == true)
    }

    @Test func aProjectMadeSincePutsThemBesideTheLine() throws {
        #expect(!TrackMapParams().legacyCornerLabelsOnApex)
        let opened = try Project.decode(try Project(displayObjects: [map]).encoded())
        #expect(mapParams(opened.displayObjects.first?.kind)?.legacyCornerLabelsOnApex == false)
    }

    @Test func anOldTemplateAndStyleKeepThemOnTheApexToo() throws {
        let template = ProjectTemplate(name: "Mine", project: Project(displayObjects: [map]))
        let oldTemplate = try saved(before: try template.data(), versionKey: "formatVersion", version: 3)
        let openedTemplate = try ProjectTemplate(data: oldTemplate)
        #expect(mapParams(openedTemplate.displayObjects.first?.kind)?.legacyCornerLabelsOnApex == true)
        let newTemplate = try ProjectTemplate(data: try template.data())
        #expect(mapParams(newTemplate.displayObjects.first?.kind)?.legacyCornerLabelsOnApex == false)

        let style = ObjectStyle(object: map)
        let oldStyle = try saved(before: try style.data(), versionKey: "formatVersion", version: 3)
        #expect(mapParams(try ObjectStyle(data: oldStyle).kind)?.legacyCornerLabelsOnApex == true)
        #expect(mapParams(try ObjectStyle(data: try style.data()).kind)?.legacyCornerLabelsOnApex == false)
    }

    @Test func onlyTrackMapsAreTouched() {
        var bar = DisplayObjectKind.bar(BarParams(channel: "speed"))
        let before = bar
        bar.pinCornerLabelsOnApex()
        #expect(bar == before)
    }
}
