import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// #68: a RaceChrono `.rcz` archive imports on its own, rather than the user being told to export
/// a CSV as well.
@Suite("RaceChrono archive")
struct RCZTests {
    func table() throws -> RawTable {
        try RCZImporter().importFile(at: try Fixtures.url("session.rcz"))
    }

    func session() throws -> TelemetrySession {
        try RCZImporter().importSession(at: try Fixtures.url("session.rcz"))
    }

    func sniff(_ name: String, _ head: String) -> FileSniff {
        FileSniff(url: URL(fileURLWithPath: "/tmp/\(name)"), head: head)
    }

    @Test func theArchiveIsRecognisedButAPlainZipIsNot() {
        #expect(RCZImporter.confidence(for: sniff("s.rcz", "PK\u{03}\u{04}")) == .certain)
        #expect(RCZImporter.confidence(for: sniff("s.zip", "PK\u{03}\u{04}")) == .no, "an .rcz by extension")
        #expect(RCZImporter.confidence(for: sniff("s.rcz", "timestamp,")) == .no, "and a zip by content")
    }

    /// The scales are exact, not fitted: each was read off a session exported both ways.
    @Test func gpsChannelsDecodeToTheirRealUnits() throws {
        let session = try session()
        #expect(try #require(session[.speed]).unit == .metersPerSecond)
        #expect(abs(try #require(session[.speed]).values[0] - 28) < 1e-6, "mm/s")
        #expect(abs(try #require(session[.altitude]).values[0] - 12) < 1e-6, "mm")
        #expect(abs(try #require(session[.heading]).values[0] - 90) < 1e-6, "millidegrees")
        #expect(abs(try #require(session[.accuracy]).values[0] - 0.4) < 1e-6, "mm")
        #expect(try #require(session[.aux("satellites")]).values[0] == 13, "unscaled")
    }

    /// Position is an int32 pair over 6,000,000 — minutes × 10⁵ — not the 1e7 most formats use.
    /// Getting that wrong puts the session in the wrong hemisphere rather than slightly off.
    @Test func positionsUseTheMinutesScale() throws {
        let session = try session()
        #expect(abs(try #require(session[.latitude]).values[0] - 38.161_025) < 1e-6)
        #expect(abs(try #require(session[.longitude]).values[0] - -122.454) < 1e-6)
    }

    /// Distance is int64 millimetres, and reading it as int32 silently truncates it — which then
    /// makes every lap delta nonsense, because those compare at the same distance into a lap.
    @Test func distanceIsReadAsSixtyFourBits() throws {
        let distance = try #require(try session()[.distance])
        #expect(abs(try #require(distance.maxValue) - 43.68) < 1e-6)
    }

    @Test func theImuDevicesKeepTheirOwnClock() throws {
        let session = try session()
        let accelerometer = try #require(session[.aux("x_acc")])
        #expect(accelerometer.unit == .gForce)
        #expect(accelerometer.count == 41, "one more record than the GPS device has")
        #expect(try #require(session[.aux("z_rate_of_rotation")]).unit == .degreesPerSecond)
    }

    /// A CAN channel is logged at its own rate and its values are float64 in a separate member.
    /// These two are of types whose names are not known, so each keeps the logger's id and the user
    /// says what it is in the attribute table (#111). `RCZChannelNameTests` has the named ones.
    @Test func canChannelsKeepTheirIdsAndTheirOwnRates() throws {
        let session = try session()
        let brake = try #require(session[.canbus("94569")])
        #expect(brake.count == 16)
        #expect(brake.maxValue == 11200)
        let rpm = try #require(session[.canbus("29001")])
        #expect(rpm.count == 32, "a different rate from the brake channel and from the GPS")
        #expect(rpm.values[0] == 4100)
    }

    /// Each CAN channel also carries the distance at every sample. It only repeats the GPS
    /// device's, and keeping it gave every CAN channel a twin under its own name.
    @Test func aCanChannelHasNoDistanceTwin() throws {
        let names = try table().columns.filter { $0.name.hasPrefix("canbus_") }.map(\.name)
        #expect(names.count == Set(names).count, "a CAN channel appears once: \(names)")
        #expect(names.count == 2)
    }

    /// The accelerometer and the gyro write a distance too, and it is the GPS device's again on
    /// their own clocks. Kept, the attribute window's column menu listed `distance` three times
    /// with nothing to tell them apart (#789). The GPS one keeps the name, so a mapping that
    /// names `distance` still reads what it read.
    @Test func onlyTheGPSDeviceGivesADistance() throws {
        let archive = try ZipArchive(contentsOf: try Fixtures.url("session.rcz"))
        let members = archive.entries.map(\.name)
        #expect(members.contains("channel_2_101_0_2_1") && members.contains("channel_3_102_0_2_1"))

        let distances = try table().columns.filter { $0.name == "distance" }
        #expect(distances.count == 1)
        #expect(distances.first?.suggestedRole == .distance)
        let session = try session()
        #expect(session.sourceColumns.filter { $0 == "distance" }.count == 1)
        #expect(abs(try #require(session[.distance]?.maxValue) - 43.68) < 1e-6)
    }

    @Test func theTrackNameAndLapsComeFromTheArchive() throws {
        let table = try table()
        #expect(table.info.trackName == "Synthetic")
        #expect(table.lapMarkers.map(\.number) == [1, 2])
        // Each lap with the start the archive gives it (#477), not only where it ended.
        #expect(table.lapMarkers.map(\.start) == [0, 0.8])
        #expect(table.lapMarkers.map(\.time) == [0.8, 1.56])
        #expect(try session().laps.count >= 1)
    }

    /// Every device samples on its own clock, so the table's axis is the union of all of them and
    /// a channel keeps the times it was actually recorded at rather than being resampled.
    @Test func theAxisIsTheUnionOfEveryDeviceClock() throws {
        let table = try table()
        #expect(table.times.count >= 41)
        #expect(table.times == table.times.sorted())
        #expect(Set(table.times).count == table.times.count, "no duplicate rows")
    }
}

/// The real archive, against the CSV export of the very same session. Neither file is committed,
/// so this skips unless `ONBOARD_SAMPLES_DIR` is set.
@Suite("RaceChrono archive against the reference session")
struct RCZReferenceTests {
    func url(_ name: String) -> URL? {
        guard let samples = ProcessInfo.processInfo.environment["ONBOARD_SAMPLES_DIR"] else { return nil }
        let url = URL(fileURLWithPath: (samples as NSString).expandingTildeInPath).appending(path: name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The archive and the CSV are two renderings of one session, so the channels they share must
    /// agree. This is the check the whole decode was derived from, kept as a test.
    @Test func theArchiveAgreesWithTheCsvExport() throws {
        guard let archive = url("session_20260823_163604_sonoma.rcz"),
            let csv = url("session_20260823_163604_sonoma_v3.csv")
        else { return }
        let fromArchive = try RCZImporter().importSession(at: archive)
        let fromCSV = try RaceChronoCSVImporter().importSession(at: csv)

        for role in [ChannelRole.speed, .altitude, .distance, .accuracy] {
            let a = try #require(fromArchive[role], "\(role.identifier) missing from the archive")
            let c = try #require(fromCSV[role], "\(role.identifier) missing from the CSV")
            #expect(
                abs(try #require(a.maxValue) - (try #require(c.maxValue))) < 0.01,
                "\(role.identifier) disagrees: \(a.maxValue ?? 0) vs \(c.maxValue ?? 0)")
        }
        #expect(fromArchive.info.trackName == "Sonoma")
    }

    /// Every vehicle channel the archive has a name for is the CSV's column of that name from that
    /// source, reading for reading (#921). This is the check the table of types was derived from:
    /// a type given the wrong name, unit or scale fails here.
    @Test func everyNamedVehicleChannelIsTheCSVColumnOfThatName() throws {
        guard let archive = url("session_20260823_163604_sonoma.rcz"),
            let csv = url("session_20260823_163604_sonoma_v3.csv")
        else { return }
        let fromArchive = try RCZImporter().importFile(at: archive)
        let fromCSV = try RaceChronoCSVImporter().importFile(at: csv)
        // Both files' clocks are Unix time; the archive's table counts from its own first sample.
        let origin = try #require(fromArchive.info.createdAt).timeIntervalSince1970
        func isVehicle(_ column: RawColumn) -> Bool {
            column.source?.hasSuffix(": canbus") == true || column.source?.hasSuffix(": obd") == true
        }
        let vehicle = fromArchive.columns.filter(isVehicle)
        #expect(!vehicle.isEmpty)
        #expect(
            Set(vehicle.map(\.name)) == Set(fromCSV.columns.filter(isVehicle).map(\.name)),
            "the archive offers the columns the CSV does")
        for column in vehicle where column.suggestedRole.map(UnnamedChannels.isUnnamed) == false {
            let counterpart = try #require(
                fromCSV.columns.first { $0.name == column.name && $0.source == column.source },
                "\(column.name) is no column of the CSV's")
            #expect(column.unit == counterpart.unit && column.suggestedRole == counterpart.suggestedRole)
            #expect(column.interpolation == counterpart.interpolation, "\(column.name)")
            let disagreeing = Self.shareDisagreeing(
                column, times: fromArchive.times.map { $0 + origin }, with: counterpart, times: fromCSV.times)
            #expect(try #require(disagreeing) < 0.01, "\(column.name)")
        }
    }

    /// The share of `other`'s readings that are not what `column` read about then: outside the
    /// lowest and highest of its readings around that moment, by more than the CSV's rounding. The
    /// CSV writes every channel at the rows' times, so a reading may be the one before or a value on
    /// the way to the next. `nil` when they share no time.
    static func shareDisagreeing(
        _ column: RawColumn, times: [Double], with other: RawColumn, times otherTimes: [Double]
    ) -> Double? {
        let samples = zip(times, column.values).compactMap { time, value in value.map { (time, $0) } }
        guard let highest = samples.map({ abs($0.1) }).max() else { return nil }
        let tolerance = max(highest * 0.001, 0.01)
        var (compared, disagreeing, index) = (0, 0, 0)
        for (time, value) in zip(otherTimes, other.values) {
            guard let value else { continue }
            while index + 1 < samples.count, samples[index + 1].0 <= time { index += 1 }
            guard index + 1 < samples.count, samples[index].0 <= time else { continue }
            let around = samples[max(0, index - 1)...min(samples.count - 1, index + 2)].map(\.1)
            guard let low = around.min(), let high = around.max() else { continue }
            compared += 1
            if value < low - tolerance || value > high + tolerance { disagreeing += 1 }
        }
        return compared > 0 ? Double(disagreeing) / Double(compared) : nil
    }

    /// The archive keeps the logger's own lap list, which is what it is worth having for.
    @Test func theLapsComeFromTheLoggerRatherThanFromAGuess() throws {
        guard let archive = url("session_20260823_163604_sonoma.rcz") else { return }
        let session = try RCZImporter().importSession(at: archive)
        #expect(session.laps.count == 9)
        // The first lap is the logger's: it begins at the first crossing of the line, after the
        // out-lap, and is not the longest lap of the session for having swallowed it (#477).
        let first = try #require(session.laps.first)
        #expect(first.isComplete && first.start > (session.timeRange?.lowerBound ?? 0))
        #expect(first.duration != session.laps.filter(\.isComplete).compactMap(\.duration).max())
        let best = session.laps.filter(\.isComplete).compactMap(\.duration).min()
        #expect(abs(try #require(best) - 116.883) < 0.01, "session.json says bestLaptime 116883 ms")
    }
}
