import Foundation
import TelemetryKit

/// Reads a RaceChrono `.rcz` session archive (#68).
///
/// A plain zip holding `session.json` (track, laps and their validity, the optimal lap),
/// `sessionfragment.json` (which device produced what) and one binary stream per channel. The CSV
/// export is the usual way in, and it loses the per-lap `isInvalid` flag and the optimal lap time;
/// the archive keeps both, and is one file instead of two.
///
/// ## The layout, as decoded against a session exported both ways
///
/// Members are named `channel_<deviceType>_<deviceId>_<canId>_<channelId>_<kind>`.
///
/// - **GPS, accelerometer and gyro** devices write one file per channel, all with the same record
///   count. Channel 1 is the device's own time axis, `int64` milliseconds. Channel 2 is distance
///   travelled in millimetres. Channel 3 is position: an `int32` pair, latitude then longitude,
///   over **6,000,000** — degrees × 60 × 10⁵, minutes rather than the usual 1e7. Everything else
///   is a scalar `int32` with a fixed scale.
/// - **CAN** channels are logged at their own rates, so each gets three files: `…_1_1` its
///   timestamps, `…_2_1` the distance at each, and `channel2_…_3` the values, as `float64`.
///
/// A session that was stopped and resumed is still one archive (#1002). The members above are its
/// first recording; each later one is in a folder of its own, `resume_1/`, `resume_2/`, …, with
/// the same member names and a `sessionfragment.json` of its own. Timestamps go on from one
/// recording to the next, distance starts again from zero in each, and `session.json` lists the
/// laps of them all. Every recording is read, as one session: `RCZImporter.recordings(in:)`.
///
/// The archive has no names, but a vehicle channel's id is RaceChrono's own number for it
/// (`RaceChronoChannelID`), so the ones whose type is known come in under the name, role and unit
/// the CSV export gives them (#921, `RaceChronoChannelTypes`). The rest keep the id —
/// `canbus:<id>`, `obd:<id>` — and the user says what each is in the attribute table (#111).
public struct RCZImporter: TelemetryImporter {
    public static let id = "racechrono-rcz"
    public static let displayName = "RaceChrono archive"
    public static let formatName = "RaceChrono .rcz"
    public static let fileExtensions = ["rcz"]

    public init() {}

    public static func confidence(for sniff: FileSniff) -> ImportConfidence {
        // A zip starts `PK\u{03}\u{04}`, and the extension is what tells an .rcz from any other zip.
        guard sniff.head.hasPrefix("PK") else { return .no }
        return fileExtensions.contains(sniff.fileExtension) ? .certain : .no
    }

    public func importFile(at url: URL) throws -> RawTable {
        let archive = try ZipArchive(contentsOf: url)
        guard let sessionData = try archive.contents(of: "session.json") else {
            throw ImportError.missingHeader("session.json")
        }
        let session = try JSONDecoder().decode(RCZSessionJSON.self, from: sessionData)
        let recordings = try Self.recordings(in: archive)
        let devices = Self.devices(in: recordings)
        guard !devices.isEmpty else { throw ImportError.noData }

        // One axis for the whole table, because every device samples on its own clock and a
        // channel must keep the times it was actually recorded at. Values land on their own
        // timestamps and are nil everywhere else; `SessionBuilder` drops the gaps.
        var axis: Set<Int64> = []
        for device in devices {
            for part in device.parts { axis.formUnion(part.timestamps) }
        }
        let times = axis.sorted()
        guard !times.isEmpty else { throw ImportError.noData }
        var index: [Int64: Int] = [:]
        index.reserveCapacity(times.count)
        for (position, time) in times.enumerated() { index[time] = position }

        // The logger's own devices before the car's, as the CSV export has them: a name both give,
        // `speed`, is read from the first column of that name, which is then the GPS's.
        var ownColumns: [RawColumn] = []
        var vehicleColumns: [RawColumn] = []
        for device in devices {
            for var column in device.columns(rowCount: times.count, index: index) {
                column.earlier?.place = ownColumns.count + vehicleColumns.count
                if device.canID == nil { ownColumns.append(column) } else { vehicleColumns.append(column) }
            }
        }

        var info = SessionInfo(sourceFormat: Self.displayName, sourceFileName: url.lastPathComponent)
        info.title = session.trackName
        info.trackName = session.trackName
        info.createdAt = session.firstTimestamp.map { Date(timeIntervalSince1970: Double($0) / 1000) }
        let origin = Double(times[0]) / 1000
        let spans = recordings.compactMap(\.span).sorted { $0.lowerBound < $1.lowerBound }
        var table = RawTable(
            info: info, times: times.map { Double($0) / 1000 - origin }, columns: ownColumns + vehicleColumns,
            lapMarkers: session.lapMarkers(origin: times[0], recordings: spans))
        // In the table's own seconds, worked out as its times are, so each holds its first and last row.
        if spans.count > 1 {
            table.recordings = spans.map {
                (Double($0.lowerBound) / 1000 - origin)...(Double($0.upperBound) / 1000 - origin)
            }
        }
        return table
    }

    /// A project saved before the channels had names reads them by number, as it did (#921).
    /// And one saved before a resumed session was read whole reads its first recording, as it
    /// did (#1002).
    public func table(_ table: RawTable, readWith options: SessionBuilder.Options) -> RawTable {
        let table = options.legacyNumberedChannels ? table.readAsEarlier() : table
        return options.legacyFirstRecordingOnly ? table.readAsFirstRecording() : table
    }

    /// Device id → the kind of device it is (1 GPS, 2 accelerometer, 3 gyro, 5 OBD-II reader,
    /// 12 CAN bus), as the `sessionfragment.json` at `path` has it: the archive's own, or the one
    /// in a later recording's folder.
    static func deviceTypes(in archive: ZipArchive, at path: String = "sessionfragment.json") throws -> [Int: Int] {
        guard let data = try archive.contents(of: path),
            let fragment = try? JSONDecoder().decode(RCZFragmentJSON.self, from: data)
        else { return [:] }
        return (fragment.devices?.items ?? []).reduce(into: [:]) { types, device in
            if let id = device.id, let type = device.type { types[id] = type }
        }
    }
}

/// `session.json`: what the logger recorded about the session as a whole.
struct RCZSessionJSON: Decodable {
    var trackName: String?
    var firstTimestamp: Int64?
    var bestLaptime: Int?
    var optimalLaptime: Int?
    var laps: [RCZLapJSON]?

    /// Lap boundaries as the logger recorded them, rather than as `SessionBuilder` would infer
    /// them from the trace: where each lap finished and where it began (#477). The first lap
    /// begins at the first crossing of the line, some way into the log; the stretch before it is
    /// the out-lap and is no lap of the logger's. A lap still being driven when the log stopped
    /// has no finish and is left to the builder, which closes the session with it.
    ///
    /// A session that was resumed was stopped more than once (#1002), and the lap being driven each
    /// time has no finish either. The last recording's is the builder's, as ever. An earlier one's
    /// ends where its recording did, unfinished, and so does a lap whose finish is not in the
    /// recording it began in: no lap is timed across the paddock. `recordings` are the first and
    /// last timestamp of each, in order.
    func lapMarkers(origin: Int64, recordings: [ClosedRange<Int64>]) -> [RawLapMarker] {
        func seconds(_ timestamp: Int64) -> Double? {
            let (elapsed, overflow) = timestamp.subtractingReportingOverflow(origin)
            return overflow ? nil : Double(elapsed) / 1000
        }
        return (laps ?? []).compactMap { lap -> RawLapMarker? in
            guard let number = lap.number else { return nil }
            let start = lap.startTimestamp
            let own = recordings.count > 1 ? start.flatMap { start in recordings.first { $0.contains(start) } } : nil
            if let finish = lap.finishTimestamp, own?.contains(finish) != false {
                return seconds(finish).map { RawLapMarker(number: number, time: $0, start: start.flatMap(seconds)) }
            }
            guard let own, let start, start < own.upperBound, lap.finishTimestamp != nil || own != recordings.last,
                let began = seconds(start), let stopped = seconds(own.upperBound)
            else { return nil }
            return RawLapMarker(number: number, time: stopped, start: began, isComplete: false)
        }
    }
}

struct RCZLapJSON: Decodable {
    var number: Int?
    var startTimestamp: Int64?
    var finishTimestamp: Int64?
}

/// `sessionfragment.json`: which device produced which streams.
private struct RCZFragmentJSON: Decodable {
    var devices: RCZDevicesJSON?
}

private struct RCZDevicesJSON: Decodable {
    var items: [RCZDeviceJSON]?
}

private struct RCZDeviceJSON: Decodable {
    var id: Int?
    var type: Int?
}
