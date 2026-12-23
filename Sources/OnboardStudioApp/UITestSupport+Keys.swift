import CoreGraphics
import Foundation
import ImageIO
import MediaKit
import ProjectModel
import TelemetryKit
import UniformTypeIdentifiers

// MARK: - Publishers that want a key (#942)

extension UITestSupport {
    /// The fixture session at Thunderhill moved to `place` in the catalogue: to one in Denmark, whose photos want a
    /// key, or in Northern Ireland, which has no open ones.
    @MainActor static func addMovedSession(to place: MovedCircuit) {
        guard let fixture = fixture(".circuit/coaching-laps-at-circuit.csv"),
            let text = try? String(contentsOf: fixture, encoding: .utf8)
        else { return }
        let moved = text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var cells = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard cells.count > 3, let latitude = Double(cells[1]), let longitude = Double(cells[2]) else {
                return String(line)
            }
            let there = place.moved(latitude: latitude, longitude: longitude)
            cells[1] = String(format: "%.6f", there.latitude)
            cells[2] = String(format: "%.6f", there.longitude)
            return cells.joined(separator: ",")
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "moved-session-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "coaching-laps-moved.csv")
        try? moved.joined(separator: "\n").write(to: copy, atomically: true, encoding: .utf8)
        LogbookModel.shared.trackDayRequest = TrackDayRequest(urls: [copy])
    }

    /// The keyed publishers as the UI tests have them: nothing is sent. A key with "refused" in it is refused, one
    /// with "silent" is not answered, and any other gets a tile of plain green, or of a satellite picture the
    /// fixture's own road (#942), if its account is not "spent".
    nonisolated static func keyedAnswer(
        to request: URLRequest, of source: AerialPhotoSource, fixtures: URL?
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
        guard !key.contains("spent") else { return (Data("Monthly quota exceeded".utf8), 403) }
        if ["tile.json", "tiles.json"].contains(request.url?.lastPathComponent) {
            return (Data(#"{"tiles":["https://"]}"#.utf8), 200)
        }
        guard source.measuringOnly != nil, let url = request.url else { return (try tile(of: 256), 200) }
        return (try tile(of: 512) { try drawRoad(in: $0, at: url, fixtures: fixtures) }, 200)
    }

    /// The picture the fixture's road is painted on, where the road is by the fixture session's laps moved to Northern
    /// Ireland, as far as it is on the tile `url` names. Mercator is straight enough over so small a place.
    nonisolated private static func drawRoad(in context: CGContext, at url: URL, fixtures: URL?) throws {
        let numbers = url.lastPathComponent.split { !$0.isNumber }.first.map(String.init)
        let path = url.pathComponents
        guard path.count > 3, let row = numbers.flatMap(Double.init), let column = Double(path[path.count - 2]),
            let zoom = Double(path[path.count - 3]), let picture = fixtures?.appending(path: "circuit.png"),
            let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw AerialPhotoLookup.Failure.unreadable }
        func pixel(_ latitude: Double, _ longitude: Double) -> CGPoint {
            let there = MovedCircuit.kirkistown.moved(latitude: latitude, longitude: longitude)
            let down = (1 - asinh(tan(there.latitude * .pi / 180)) / .pi) / 2
            return CGPoint(
                x: ((there.longitude + 180) / 360 * exp2(zoom) - column) * 512,
                y: 512 - (down * exp2(zoom) - row) * 512)
        }
        // The box `make-aerial-fixture.py` painted it over.
        let (southWest, northEast) = (pixel(39.537, -122.336), pixel(39.542, -122.325))
        context.interpolationQuality = .high
        context.draw(
            image,
            in: CGRect(
                x: southWest.x, y: southWest.y, width: northEast.x - southWest.x, height: northEast.y - southWest.y))
    }

    /// A tile of plain green with what `draw` puts on it.
    nonisolated private static func tile(of side: Int, draw: (CGContext) throws -> Void = { _ in }) throws -> Data {
        let data = NSMutableData()
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw AerialPhotoLookup.Failure.unreadable }
        context.setFillColor(CGColor(red: 0.35, green: 0.5, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        try draw(context)
        guard let image = context.makeImage() else { throw AerialPhotoLookup.Failure.unreadable }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw AerialPhotoLookup.Failure.unreadable }
        return data as Data
    }
}

/// Where the UI tests move the fixture session, which was driven at Thunderhill.
nonisolated enum MovedCircuit {
    case djursland, kirkistown

    /// The catalogue's places of Ring Djursland, whose photos want a key, and of Kirkistown, which has none open.
    nonisolated private var place: (latitude: Double, longitude: Double) {
        let circuit = CircuitCatalog.circuit(id: self == .djursland ? "Q194546" : "Q6415707")
        return (circuit?.latitude ?? 0, circuit?.longitude ?? 0)
    }

    /// As far from the circuit's place as it was from Thunderhill's, in metres.
    nonisolated func moved(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double) {
        let from = CircuitCatalog.circuit(id: "Q7799154")
        let (fromLatitude, fromLongitude) = (from?.latitude ?? 0, from?.longitude ?? 0)
        let wider = cos(fromLatitude * .pi / 180) / cos(place.latitude * .pi / 180)
        return (latitude - fromLatitude + place.latitude, (longitude - fromLongitude) * wider + place.longitude)
    }
}
