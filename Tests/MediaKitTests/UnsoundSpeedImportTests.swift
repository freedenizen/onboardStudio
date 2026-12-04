import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #780 through the door a project uses: a data input made since leaves the speed recorded where
/// the GPS was unsound out of what its objects show; one saved before shows every reading.
@Suite("Speed shown around unsound GPS in a project (#780)")
struct UnsoundSpeedImportTests {
    typealias Gap = GPSQuality.Gap

    /// Speed and a time column, 60 s at ten readings a second, with one stretch reported unsound.
    static func session() -> TelemetrySession {
        let times = (0..<600).map { Double($0) / 10 }
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(
                    role: .speed, name: "Speed", unit: .metersPerSecond, times: times,
                    values: times.map { $0 > 20 && $0 < 30 ? 99 : 25 }),
                Channel(role: .rpm, name: "RPM", unit: .rpm, times: times, values: times.map { _ in 4000 }),
            ])
        session.gpsQuality = GPSQuality(rateHertz: 10, precisionMeters: 1, unsoundStretches: [Gap(start: 20, end: 30)])
        return session
    }

    @Test func aNewInputLeavesTheStretchOut() {
        var session = Self.session()
        ProjectCompiler.showSoundSpeed(of: &session, settings: DataInputSettings())
        #expect(session.speedLeftOut == [Gap(start: 20, end: 30)])
        #expect(TelemetrySampler(session: session).value(of: .speed, at: 25) == nil, "10 s is longer than 3 s")
        #expect(session[.speed]?.maxValue == 99, "the channel itself is as the file has it")
    }

    @Test func itsBridgeComesFromTheSettings() {
        var session = Self.session()
        var settings = DataInputSettings()
        settings.unsoundBridgeSeconds = 10
        ProjectCompiler.showSoundSpeed(of: &session, settings: settings)
        #expect(TelemetrySampler(session: session).value(of: .speed, at: 25) == 25)
    }

    @Test func anInputSavedBeforeShowsEveryReading() {
        var session = Self.session()
        var settings = DataInputSettings()
        settings.legacyUnsoundSpeedShown = true
        ProjectCompiler.showSoundSpeed(of: &session, settings: settings)
        #expect(session.shownReadings.isEmpty && session.speedLeftOut.isEmpty)
        #expect(TelemetrySampler(session: session).value(of: .speed, at: 25) == 99)
    }

    @Test func theRolesShownAreSpeedItsDeltaAndTheFieldsWorkedOutFromThem() {
        let fields = [
            CalculatedFieldSpec(name: "Double", expression: "[aux:Kph] * 2"),
            CalculatedFieldSpec(name: "Kph", expression: "speed * 3.6"),
            CalculatedFieldSpec(name: "Gain", expression: "speedDelta"),
            CalculatedFieldSpec(name: "Revs", expression: "rpm / 1000"),
            CalculatedFieldSpec(name: "Broken", expression: "speed +"),
        ]
        let roles = ProjectCompiler.speedRoles(calculatedFields: fields)
        #expect(Set(roles) == [.speed, .speedDelta, .aux("Kph"), .aux("Double"), .aux("Gain")])
    }

    @Test func aCalculatedFieldFromSpeedHasNoReadingWhereSpeedHasNone() throws {
        var session = Self.session()
        try session.addCalculatedField(CalculatedField(name: "Kph", expression: "speed * 3.6"))
        try session.addCalculatedField(CalculatedField(name: "Revs", expression: "rpm / 1000"))
        var settings = DataInputSettings()
        settings.calculatedFields = [
            CalculatedFieldSpec(name: "Kph", expression: "speed * 3.6"),
            CalculatedFieldSpec(name: "Revs", expression: "rpm / 1000"),
        ]
        ProjectCompiler.showSoundSpeed(of: &session, settings: settings)
        let sampler = TelemetrySampler(session: session)
        #expect(sampler.value(of: .aux("Kph"), at: 25) == nil)
        #expect(sampler.value(of: .aux("Revs"), at: 25) == 4)
    }

    /// A file with no stretch to leave out reads exactly as before, flag or not: every telemetry
    /// fixture that imports. One with a stretch shows its sound readings exactly as recorded.
    @Test func everyFixtureWithNothingUnsoundShowsWhatItAlwaysDid() throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: TrackDayImportTests.fixtures, includingPropertiesForKeys: nil
        )
        .filter { !$0.hasDirectoryPath }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var legacy = DataInputSettings()
        legacy.legacyUnsoundSpeedShown = true
        var checked: [String] = []
        for url in files {
            guard let new = try? ProjectCompiler.importData(at: url, settings: DataInputSettings()),
                let old = try? ProjectCompiler.importData(at: url, settings: legacy)
            else { continue }
            let name = url.lastPathComponent
            #expect(old.shownReadings.isEmpty, "\(name)")
            #expect(new.channels == old.channels, "\(name): the channels are the file's")
            let newSampler = TelemetrySampler(session: new)
            let oldSampler = TelemetrySampler(session: old)
            guard let range = old.timeRange else { continue }
            let step = max((range.upperBound - range.lowerBound) / 500, 0.01)
            for time in stride(from: range.lowerBound - 1, through: range.upperBound + 1, by: step) {
                if new.unsoundStretches.contains(where: { $0.start <= time && time <= $0.end }) { continue }
                if new.unsoundStretches.isEmpty {
                    #expect(newSampler.sample(at: time) == oldSampler.sample(at: time), "\(name) at \(time)")
                }
            }
            let lap = old.laps.first
            if new.unsoundStretches.isEmpty {
                #expect(new.shownReadings.isEmpty, "\(name)")
                #expect(SessionStats(session: new, leavingOut: new.speedLeftOut) == SessionStats(session: old))
                if let lap {
                    #expect(
                        SessionStats(lap: lap, in: new, leavingOut: new.speedLeftOut) == SessionStats(lap: lap, in: old)
                    )
                }
            }
            checked.append(name)
        }
        #expect(checked.count >= 14, "every telemetry fixture: \(checked)")
    }
}
