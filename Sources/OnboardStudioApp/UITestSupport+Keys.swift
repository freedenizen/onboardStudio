import CoreGraphics
import Foundation
import ImageIO
import MediaKit
import ProjectModel
import TelemetryKit
import UniformTypeIdentifiers

// MARK: - Publishers that want a key (#942)

extension UITestSupport {
    /// The fixture session at Thunderhill moved to Ring Djursland, as wide there in metres as it was.
    @MainActor static func addDanishSession() {
        guard let fixture = fixture(".circuit/coaching-laps-at-circuit.csv"),
            let text = try? String(contentsOf: fixture, encoding: .utf8),
            let from = CircuitCatalog.circuit(id: "Q7799154"), let to = CircuitCatalog.circuit(id: "Q194546")
        else { return }
        let wider = cos(from.latitude * .pi / 180) / cos(to.latitude * .pi / 180)
        let moved = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard cells.count > 3, let latitude = Double(cells[1]), let longitude = Double(cells[2]) else {
                return String(line)
            }
            cells[1] = String(format: "%.6f", latitude - from.latitude + to.latitude)
            cells[2] = String(format: "%.6f", (longitude - from.longitude) * wider + to.longitude)
            return cells.joined(separator: ",")
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "danish-session-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "coaching-laps-in-denmark.csv")
        try? moved.joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
        LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [copy])
    }

    /// The keyed publishers as the UI tests have them: nothing is sent. A key with "refused" in it is refused, one
    /// with "silent" is not answered, and any other gets a tile of plain green.
    nonisolated static func keyedAnswer(
        to request: URLRequest, of source: AerialPhotoSource
    ) throws -> AerialPhotoFetcher.Answer {
        let key: String? =
            switch source.key?.place {
            case .header(let name): request.value(forHTTPHeaderField: name)
            case .userName:
                request.value(forHTTPHeaderField: "Authorization")?.split(separator: " ").last
                    .flatMap { Data(base64Encoded: String($0)) }.flatMap { String(data: $0, encoding: .utf8) }
            case .query(let name):
                request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?
                    .first { $0.name == name }?.value
            case nil: nil
            }
        guard let key, !key.contains("refused") else { return (Data(), 401) }
        guard !key.contains("silent") else { throw URLError(.timedOut) }
        if request.url?.lastPathComponent == "tile.json" { return (Data(#"{"tiles":["https://"]}"#.utf8), 200) }
        return (try greenTile(), 200)
    }

    nonisolated private static func greenTile() throws -> Data {
        let data = NSMutableData()
        guard
            let context = CGContext(
                data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw AerialPhotoLookup.Failure.unreadable }
        context.setFillColor(CGColor(red: 0.35, green: 0.5, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
        guard let image = context.makeImage() else { throw AerialPhotoLookup.Failure.unreadable }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw AerialPhotoLookup.Failure.unreadable }
        return data as Data
    }
}
