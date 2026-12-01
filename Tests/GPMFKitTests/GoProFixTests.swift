import Foundation
import Testing

@testable import GPMFKit
@testable import TelemetryKit

/// #753: a GoPro recording says where its receiver had no full fix — no fix, a 2D fix, or a
/// dilution of precision past `maximumDOP` — as stretches of the session, and its columns are what
/// they were.
@Suite("GoPro stretches without a full fix (#753)")
struct GoProFixTests {
    /// One payload a second of ten GPS9 rows, row `i` of the recording at `i / 10` s.
    static func recording(_ rows: [(fix: Int, dop: Double)]) throws -> URL {
        let gps = rows.enumerated().map { index, row in
            GPMFFixture.GPSRow(
                lat: 38.1 + Double(index) * 0.00002, lon: -122.4, speed: 20 + Double(index % 7), days: 9731,
                secs: 84946 + Double(index) / 10, fix: row.fix, dop: row.dop)
        }
        let payloads = stride(from: 0, to: gps.count, by: 10).map { start in
            GPMFFixture.payload(streams: [
                GPMFFixture.gpsStream(
                    rows: Array(gps[start..<min(start + 10, gps.count)]), startMicros: UInt64(start) * 100_000)
            ])
        }
        return try GPMFFixture.write(GPMFFixture.mp4(payloads: payloads, durationMs: 1000))
    }

    static func close(_ a: [GPSQuality.Gap], _ b: [(Double, Double)]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0.start - $1.0) < 1e-6 && abs($0.end - $1.1) < 1e-6 }
    }

    @Test func rowsWithoutAFullFixAreReportedAsStretches() throws {
        // 0.0–0.2 s no fix; 1.0–1.3 s a 2D fix; 2.5 s a DOP past the maximum; the rest 3D.
        var rows = [(fix: Int, dop: Double)](repeating: (3, 1.2), count: 30)
        for index in 0...2 { rows[index] = (0, 99.99) }
        for index in 10...13 { rows[index] = (2, 2.0) }
        rows[25] = (3, GoProTelemetry.maximumDOP + 5)
        let url = try Self.recording(rows)
        defer { try? FileManager.default.removeItem(at: url) }
        let table = try GoProTelemetry.importFile(at: url)
        #expect(Self.close(table.withoutFix, [(0, 0.2), (1.0, 1.3), (2.5, 2.5)]))

        // The columns are as they were: a row with no fix, or a hopeless DOP, has no position and
        // no speed; a 2D fix keeps both; every row keeps its DOP and fix.
        let lat = try #require(table.column(named: "Latitude"))
        let speed = try #require(table.column(named: "Speed (2D)"))
        let fix = try #require(table.column(named: "GPS fix"))
        let dop = try #require(table.column(named: "GPS DOP"))
        func row(_ time: Double) -> Int { table.times.firstIndex { abs($0 - time) < 1e-6 } ?? -1 }
        let none = row(0.1)
        let twoD = row(1.1)
        let hopeless = row(2.5)
        let full = row(2.4)
        #expect([none, twoD, hopeless, full].allSatisfy { $0 >= 0 })
        guard [none, twoD, hopeless, full].allSatisfy({ $0 >= 0 }) else { return }
        #expect(lat.values[none] == nil && speed.values[none] == nil)
        #expect(lat.values[twoD] != nil && speed.values[twoD] != nil)
        #expect(lat.values[hopeless] == nil && speed.values[hopeless] == nil)
        #expect(lat.values[full] != nil && speed.values[full] != nil)
        #expect(fix.values[twoD] == 2 && dop.values[none].map { abs($0 - 99.99) < 1e-6 } == true)
        #expect(
            table.columns.map(\.name) == [
                "Latitude", "Longitude", "Altitude", "Speed (2D)", "Speed (3D)", "GPS DOP", "GPS fix",
            ])

        // And the session's GPS carries them as stretches its figures leave out.
        let session = SessionBuilder.build(table)
        let stretches = try #require(session.gpsQuality?.unsoundStretches)
        for stretch in table.withoutFix {
            #expect(stretches.contains { $0.start <= stretch.start && $0.end >= stretch.end })
        }
    }

    @Test func aRecordingWithAFullFixThroughoutReportsNone() throws {
        let url = try Self.recording(Array(repeating: (3, 1.2), count: 30))
        defer { try? FileManager.default.removeItem(at: url) }
        let table = try GoProTelemetry.importFile(at: url)
        #expect(table.withoutFix.isEmpty)
        #expect(table.column(named: "Speed (2D)")?.values.allSatisfy { $0 != nil } == true)
    }

    @Test func gps5RowsCarryNoFixOfTheirOwnAndReportNone() throws {
        let rows: [[Double]] = (0..<10).map { [38.1 + Double($0) * 0.00002, -122.4, 12, 20, 20.1] }
        let stream = GoProTelemetry.Stream(
            key: "GPS5", name: "GPS (Lat., Long., Alt., 2D speed, 3D speed)", scale: [], typeString: nil,
            orientation: nil, startMicros: 0, rows: rows)
        let payload = GoProTelemetry.Payload(time: 0, duration: 1, streams: [stream])
        let table = try GoProTelemetry.table(from: [payload], deviceName: "HERO8 Black")
        #expect(table.withoutFix.isEmpty)
        #expect(table.column(named: "Latitude")?.values.compactMap(\.self).count == 10)
    }
}
