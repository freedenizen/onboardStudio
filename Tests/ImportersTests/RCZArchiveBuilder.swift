import Foundation

/// A RaceChrono archive made in a test, for the layouts of a resumed session (#1002) that a
/// fixture file each would be too many for. Every value is invented.
///
/// A recording is a GPS (device 100) reading ten times a second, heading north at 30 m/s from the
/// same place each time, with its distance counted from zero; and, when asked for, a CAN bus's
/// engine speed (device 200) twice a second. `Scripts/make-rcz-fixtures.py` has the layout.
struct RCZArchiveBuilder {
    struct Recording {
        /// "" for the members at the top of the archive, else "resume_<number>/".
        var folder: String
        /// Its first timestamp, in the logger's milliseconds.
        var start: Int64
        var samples: Int
        var hasGPS = true
        var hasEngineSpeed = false
        /// Whether the folder has a `sessionfragment.json` of its own.
        var isDescribed = true

        /// Its last timestamp.
        var end: Int64 { start + Int64(100 * (samples - 1)) }
    }

    /// A lap of `session.json`'s list: begun and finished at these timestamps, or never finished.
    struct Lap {
        var number: Int
        var start: Int64
        var finish: Int64?
    }

    static let start: Int64 = 1_787_528_100_000
    static let engineSpeed = 10_024

    var recordings: [Recording]
    var laps: [Lap] = []
    /// The members in this order when given, by folder: a zip lists them in no particular one.
    var order: [String]?

    // MARK: - Members

    func members() throws -> [(name: String, data: Data)] {
        let listed = laps.map { lap -> [String: Any] in
            var entry: [String: Any] = ["number": lap.number, "startTimestamp": lap.start, "isInvalid": false]
            entry["finishTimestamp"] = lap.finish
            return entry
        }
        let session: [String: Any] = [
            "version": 1, "trackName": "Synthetic", "firstTimestamp": recordings.map(\.start).min() ?? Self.start,
            "laps": listed,
        ]
        var members = [(name: "session.json", data: try JSONSerialization.data(withJSONObject: session))]
        let folders = order ?? recordings.map(\.folder)
        for folder in folders {
            for recording in recordings where recording.folder == folder {
                members += try Self.members(of: recording)
            }
        }
        return members
    }

    static func members(of recording: Recording) throws -> [(name: String, data: Data)] {
        var members: [(name: String, data: Data)] = []
        let folder = recording.folder
        if recording.isDescribed {
            var devices: [[String: Int]] = [
                ["id": 100, "model": 121, "type": 1], ["id": 101, "model": 121, "type": 2],
            ]
            if recording.hasEngineSpeed { devices.append(["id": 200, "model": 404, "type": 12]) }
            let fragment: [String: Any] = [
                "version": 1, "firstTimestamp": recording.start, "devices": ["items": devices],
            ]
            members.append((folder + "sessionfragment.json", try JSONSerialization.data(withJSONObject: fragment)))
        }
        let steps = 0..<recording.samples
        let clock = steps.map { recording.start + Int64(100 * $0) }
        if recording.hasGPS {
            let places = steps.flatMap { [Int32(228_966_150 + 162 * $0), Int32(-734_724_000)] }
            members += [
                (folder + "channel_1_100_0_1_1", packed(clock)),
                (folder + "channel_1_100_0_2_1", packed(steps.map { Int64(3_000 * $0) })),
                (folder + "channel_1_100_0_3_1", packed(places)),
                (folder + "channel_1_100_0_4_0", packed(steps.map { _ in Int32(30_000) })),
            ]
        }
        // The accelerometer logs in every recording, on the same clock.
        members += [
            (folder + "channel_2_101_0_1_1", packed(clock)),
            (folder + "channel_2_101_0_9_0", packed(steps.map { Int32(100 * ($0 % 7)) })),
        ]
        if recording.hasEngineSpeed {
            let ticks = stride(from: 0, to: recording.samples, by: 5)
            let name = "\(folder)channel_12_200_\(engineSpeed)_"
            members += [
                (name + "1_1", packed(ticks.map { recording.start + Int64(100 * $0) })),
                (name + "2_1", packed(ticks.map { Int64(3_000 * $0) })),
                ("\(folder)channel2_12_200_\(engineSpeed)_\(engineSpeed)_3", packed(ticks.map { 4_000 + Double($0) })),
            ]
        }
        return members
    }

    static func packed<Value>(_ values: [Value]) -> Data {
        values.withUnsafeBytes { Data($0) }
    }

    // MARK: - The zip

    /// The archive written to a folder of its own in the temporary directory; the caller removes it.
    func write() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "rcz-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "session.rcz")
        try Self.zip(try members()).write(to: url)
        return url
    }

    /// A zip of `members`, each stored and not deflated.
    static func zip(_ members: [(name: String, data: Data)]) -> Data {
        var file = Data()
        var directory = Data()
        for member in members {
            let name = Data(member.name.utf8)
            let offset = UInt32(file.count)
            // Version, flags, method (stored), time and date; then the checksum, both sizes and the name's length.
            var described = Data()
            described.append(little: UInt16(20), UInt16(0), UInt16(0), UInt16(0), UInt16(0x21))
            described.append(little: crc32(member.data), UInt32(member.data.count), UInt32(member.data.count))
            described.append(little: UInt16(name.count), UInt16(0))
            file.append(little: UInt32(0x0403_4b50))
            file.append(described)
            file.append(name)
            file.append(member.data)
            directory.append(little: UInt32(0x0201_4b50))
            directory.append(little: UInt16(20))
            directory.append(described)
            // No comment, disk 0, no attributes; then where the member is.
            directory.append(little: UInt16(0), UInt16(0), UInt16(0))
            directory.append(little: UInt32(0), offset)
            directory.append(name)
        }
        let count = UInt16(members.count)
        var end = Data()
        end.append(little: UInt32(0x0605_4b50))
        end.append(little: UInt16(0), UInt16(0), count, count)
        end.append(little: UInt32(directory.count), UInt32(file.count))
        end.append(little: UInt16(0))
        return file + directory + end
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        return ~crc
    }
}

extension Data {
    fileprivate mutating func append<each Value: FixedWidthInteger>(little values: repeat each Value) {
        for value in repeat each values {
            Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
        }
    }
}
