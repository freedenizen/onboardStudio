import CoreGraphics
import Foundation
import Synchronization
import TelemetryKit
import Testing

@testable import MediaKit
@testable import ProjectModel

/// #942: asking for a company's satellite picture leaves none of it on disk. What is proved here is the app's own way of
/// asking, from `AerialPhotoKeys` down through `AerialPhotoRequest` and the system's loading, with a protocol in the
/// place of the network; the picture is then looked for wherever the app or the system could have left it.
///
/// Not proved here: what Track Edges… and the logbook do with the picture once they have it. The app has no unit tests,
/// so reading its pixels and keeping a note stand in for the sheet, its map and `keepMeasured`. That the sheet lets the
/// picture go is held by `SatellitePictureUITests`, and that the photos' folder refuses one by `MeasuringPictureTests`.
@MainActor @Suite("Asking for a satellite picture writes none of it down (#942)", .serialized)
struct MeasuringPictureOnDiskTests {
    /// The fixture's road from above, as the company's tiles have it: of one colour no other test paints, and each
    /// with words of its own in it.
    final class Company: URLProtocol, @unchecked Sendable {
        static let marker = "satellite-\(UUID().uuidString)"
        static let colour: [UInt8] = [83, 131, 47]
        static let sent = Mutex<[Data]>([])

        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            guard let url = request.url,
                let image = try? AerialPhotoSourcesFetchTests.image(512, 512, { _, _ in Self.colour }),
                let png = try? AerialPhotoSourcesFetchTests.png(image),
                // It asks to be kept, as Mapbox's do, for twelve hours.
                let response = HTTPURLResponse(
                    url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                    headerFields: ["Cache-Control": "public, max-age=43200", "Content-Type": "image/png"])
            else { return }
            // What follows the end of a PNG is no part of the image, and is of the answer.
            let body = png + Data(Self.marker.utf8)
            Self.sent.withLock { $0.append(body) }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// Every file below `folder` written since `date`.
    private static func files(below folder: URL, since date: Date) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        return (all?.compactMap { $0 as? URL } ?? []).filter { file in
            let values = try? file.resourceValues(forKeys: Set(keys))
            return values?.isRegularFile == true && (values?.contentModificationDate ?? .distantPast) >= date
        }
    }

    /// Whether a file is the picture, one of its tiles or made of them, by its bytes or by its look.
    private static func hasPicture(_ data: Data) -> Bool {
        if data.range(of: Data(Company.marker.utf8)) != nil { return true }
        guard let image = AerialPhotoStore.image(from: data), let pixels = PicturePixels(image, maximumSide: 16) else {
            return false
        }
        // To within what a JPEG does to a plain colour.
        return stride(from: 0, to: pixels.bytes.count, by: 4).allSatisfy { at in
            (0..<3).allSatisfy { abs(Int(pixels.bytes[at + $0]) - Int(Company.colour[$0])) <= 4 }
        }
    }

    @Test func nothingOfThePictureIsLeftByAskingForIt() async throws {
        let began = Date().addingTimeInterval(-1)
        let folder = FileManager.default.temporaryDirectory.appending(path: "satellite-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AerialPhotoStore(directory: folder)
        let configuration = try #require(AerialPhotoRequest.configuration.copy() as? URLSessionConfiguration)
        configuration.protocolClasses = [Company.self]
        let session = URLSession(configuration: configuration)
        let keys = AerialPhotoKeys(
            store: AerialPhotoKeyTests.Keychain().store,
            load: { try await AerialPhotoRequest.answer(to: $0, through: session) }, canAskAgain: { _ in })
        for source in AerialPhotoSource.measuring {
            #expect(keys.enter("key", for: source))
            let photo = try await keys.measuringPicture(
                of: MeasuringPictureTests.box, for: "Q1", from: [source], pause: .zero)
            #expect(photo.background.image.width > 500)
            // In the place of Track Edges… and `keepMeasured`: its pixels are read and a note is kept.
            _ = PicturePixels(photo.background.image)
            try store.setEdgeNote(EdgeNote(session: UUID(), refusal: .unclear), for: "Q1")
        }
        let sent = Company.sent.withLock { $0 }
        #expect(sent.count >= 4, "the picture came through the system's loading")
        #expect(sent.allSatisfy(Self.hasPicture), "the search would know it")

        // The photos' folder has the note alone, and no record of a photo.
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["edge-notes.json"])
        #expect(store.records().isEmpty)
        // The system's cache was not given it, though the answer may be kept.
        #expect(configuration.urlCache == nil)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .map { $0.appending(path: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName) }
        for place in [
            FileManager.default.temporaryDirectory,
            FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/OnboardStudio"),
        ] + caches {
            for file in Self.files(below: place, since: began) {
                let data = (try? Data(contentsOf: file)) ?? Data()
                #expect(!Self.hasPicture(data), "\(file.path)")
            }
        }
    }
}
