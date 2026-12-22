import CoreGraphics
import Foundation
import ImageIO
import RenderKit
import UniformTypeIdentifiers

/// The Apple Maps pictures kept on disk for projects saved with one (#919): for each, a PNG and a JSON
/// record of where it lies. One that nothing has used for `unusedAge` is deleted; the files'
/// modification date says when it was last used.
struct MapSnapshotStore: Sendable {
    /// How long a picture is kept without being used: 30 days.
    static let unusedAge: TimeInterval = 30 * 24 * 60 * 60

    let directory: URL

    /// Defaults to `~/Library/Caches/OnboardStudio/maps`. Tests pass their own.
    init(directory: URL? = nil) {
        let caches =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? caches.appending(path: "OnboardStudio/maps")
    }

    /// Deletes the pictures last used more than `unusedAge` before `now`. A picture and its record go
    /// together, by the later of their dates.
    func sweep(now: Date) {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let kept = files.filter { ["json", "png"].contains($0.pathExtension) }
        for pair in Dictionary(grouping: kept, by: { $0.deletingPathExtension().lastPathComponent }).values {
            let used = pair.compactMap {
                try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            }
            guard let last = used.max(), now.timeIntervalSince(last) > Self.unusedAge else { continue }
            for file in pair { try? FileManager.default.removeItem(at: file) }
        }
    }

    private func markUsed(_ request: MapBackgroundRequest, now: Date) {
        for file in [record(for: request), picture(for: request)] {
            try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        }
    }

    func record(for request: MapBackgroundRequest) -> URL {
        directory.appending(path: "\(Self.cacheName(request)).json")
    }

    func picture(for request: MapBackgroundRequest) -> URL {
        directory.appending(path: "\(Self.cacheName(request)).png")
    }

    struct Record: Codable {
        var request: MapBackgroundRequest
        var centerX: Double
        var centerY: Double
        var pixelsPerDegreeLongitude: Double
        var pixelsPerDegreeLatitude: Double
    }

    static func cacheName(_ request: MapBackgroundRequest) -> String {
        let text =
            "\(request.style.rawValue)|\(request.minLatitude)|\(request.maxLatitude)|\(request.minLongitude)"
            + "|\(request.maxLongitude)|\(MapSnapshotService.snapshotSize)"
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// The picture kept for `request`, marked as used `now`.
    func load(_ request: MapBackgroundRequest, now: Date) -> MapBackground? {
        guard let data = try? Data(contentsOf: record(for: request)),
            let record = try? JSONDecoder().decode(Record.self, from: data),
            record.request == request, let source = CGImageSourceCreateWithURL(picture(for: request) as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        markUsed(request, now: now)
        return MapBackground(
            request: request, image: image, centerPoint: CGPoint(x: record.centerX, y: record.centerY),
            pixelsPerDegreeLongitude: record.pixelsPerDegreeLongitude,
            pixelsPerDegreeLatitude: record.pixelsPerDegreeLatitude)
    }

    func save(_ background: MapBackground, now: Date) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let png = picture(for: background.request)
        guard let destination = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw MapSnapshotService.SnapshotError.noImage }
        CGImageDestinationAddImage(destination, background.image, nil)
        guard CGImageDestinationFinalize(destination) else { throw MapSnapshotService.SnapshotError.noImage }
        let record = Record(
            request: background.request, centerX: background.centerPoint.x, centerY: background.centerPoint.y,
            pixelsPerDegreeLongitude: background.pixelsPerDegreeLongitude,
            pixelsPerDegreeLatitude: background.pixelsPerDegreeLatitude)
        try JSONEncoder().encode(record).write(to: self.record(for: background.request))
        markUsed(background.request, now: now)
    }
}
