import Foundation
import Testing

@testable import ProjectModel

/// #792: speed is spelled km/h, coaching names the session's best lap as such, and a timer's Best
/// mode shows the session's best — in new projects. A project saved before keeps what it drew.
@Suite("Wording migration (#792)")
struct WordingMigrationTests {
    var project: Project {
        Project(displayObjects: [
            DisplayObject.makeDefault(kind: .timer(TimerParams(mode: .bestLap)), inputID: nil, index: 0),
            DisplayObject.makeDefault(kind: .speedometer(GaugeParams.speedometer(unit: .kph)), inputID: nil, index: 0),
        ])
    }

    func timers(_ project: Project) -> [TimerParams] {
        project.displayObjects.compactMap { if case .timer(let params) = $0.kind { params } else { nil } }
    }

    @Test func aNewProjectHasTheNewWords() throws {
        let made = project
        #expect(!made.settings.legacyKphLabel && !made.settings.legacyBestLapPhrase)
        #expect(timers(made).map(\.bestLap) == [.session])
        // And keeps them through a save.
        let again = try Project.decode(try made.encoded())
        #expect(!again.settings.legacyKphLabel && !again.settings.legacyBestLapPhrase)
        #expect(timers(again).map(\.bestLap) == [.session])
    }

    @Test func aProjectSavedAtSchema10KeepsWhatItDrew() throws {
        var root = try #require(try JSONSerialization.jsonObject(with: try project.encoded()) as? [String: Any])
        root["schemaVersion"] = 10
        // A schema-10 file has none of the new keys.
        var settings = try #require(root["settings"] as? [String: Any])
        settings["legacyKphLabel"] = nil
        settings["legacyBestLapPhrase"] = nil
        root["settings"] = settings
        let opened = try Project.decode(try JSONSerialization.data(withJSONObject: root))
        #expect(opened.schemaVersion == Project.currentSchemaVersion)
        #expect(opened.settings.legacyKphLabel && opened.settings.legacyBestLapPhrase)
        #expect(timers(opened).map(\.bestLap) == [.soFar])
        // Saved again, it keeps them.
        let again = try Project.decode(try opened.encoded())
        #expect(again.settings.legacyKphLabel && again.settings.legacyBestLapPhrase)
        #expect(timers(again).map(\.bestLap) == [.soFar])
    }

    @Test func aStyleSavedAtFormat2KeepsItsTimersBestSoFar() throws {
        var style = ObjectStyle(
            object: DisplayObject.makeDefault(kind: .timer(TimerParams(mode: .bestLap)), inputID: nil, index: 0))
        style.formatVersion = 2
        let opened = try ObjectStyle(data: try JSONEncoder().encode(style))
        guard case .timer(let params) = opened.kind else {
            Issue.record("The style lost its timer")
            return
        }
        #expect(params.bestLap == .soFar)
    }

    @Test func everyScreenSpellsKilometresPerHourTheSameWay() {
        #expect(SpeedUnitSetting.kph.displayName == "km/h")
        #expect(SpeedDisplayUnit.kph.symbol == "km/h")
        // What a file and the preferences hold is unchanged.
        #expect(SpeedUnitSetting.kph.rawValue == "kph")
    }
}
