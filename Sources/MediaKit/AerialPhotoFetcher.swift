import CoreGraphics
import Foundation
import ProjectModel
import RenderKit

/// Asks the sources that may have a circuit's photo for it and keeps the answer (#918, #942). `load` is the
/// request itself — the app's, or a test's that sends nothing — so what is asked, tried again and kept is
/// tested without one.
public struct AerialPhotoFetcher: Sendable {
    public typealias Answer = (data: Data, status: Int)

    public enum Failure: Error, Equatable {
        case answer(Int)
        /// The publisher does not take the driver's key.
        case keyRefused
        /// There is no key for a source that wants one, or the address is not that source's.
        case keyWithheld
    }

    /// There was no photo, and these sources refused the key they were asked with: they neither have none nor failed
    /// to answer.
    public struct KeyRefused: Error, Equatable {
        public let sources: [String]
    }

    let store: AerialPhotoStore
    /// The driver's own keys, by source.
    let keys: [String: AerialPhotoKey]
    let load: @Sendable (URLRequest) async throws -> Answer
    /// How long to wait before the one more try that a server's own error gets.
    let pause: Duration

    public init(
        store: AerialPhotoStore, keys: [String: AerialPhotoKey], pause: Duration = .seconds(2),
        load: @escaping @Sendable (URLRequest) async throws -> Answer
    ) {
        self.store = store
        self.keys = keys
        self.pause = pause
        self.load = load
    }

    /// With no key, so of the sources that want none.
    init(
        store: AerialPhotoStore, pause: Duration, load: @escaping @Sendable (URL) async throws -> Answer
    ) {
        self.init(store: store, keys: [:], pause: pause) { request in
            guard let url = request.url else { throw AerialPhotoLookup.Failure.unreadable }
            return try await load(url)
        }
    }

    /// A source's picture of the box, and how much of the place is in it.
    private struct Found {
        let source: AerialPhotoSource
        let data: Data
        let extent: GeoBox
        let shown: Int
        let pixels: Int

        /// Nothing, or too little, of the place to be a photo of it.
        var isNone: Bool {
            switch source.service {
            case .imageServer: AerialPhotoLookup.isBlank(shown: shown, of: pixels)
            case .webMap, .mapServer, .tiles: AerialPhotoLookup.isMostlyMissing(shown: shown, of: pixels)
            }
        }
        var share: Double { Double(shown) / Double(max(pixels, 1)) }
        var isWhole: Bool { AerialPhotoLookup.isWhole(shown: shown, of: pixels) }
    }

    /// The photo of `box` for `circuit`, fetched and kept, or a record kept that there is none there.
    ///
    /// The `sources` are asked in order until one has a picture that shows the whole place. When none has, the
    /// one that shows most is kept, as at a state's border: the one the circuit has too, when it is of this very
    /// box. A source that could not be reached or did not answer the question is noted with it, to be asked
    /// again. Throws when there was no photo and one did not answer. That the others had none is remembered, so
    /// that they are not asked again with it. One that wants a key is asked when there is one, and is noted with a
    /// photo of a part of the place when there is none or it was refused; with no photo a refusal throws
    /// `KeyRefused`.
    ///
    /// A photo the circuit had of less than this box stays, and this throws, when its own source gave no answer
    /// and no other has the whole place: a neighbour's may show less of what the circuit has now.
    @discardableResult
    public func fetch(
        _ box: GeoBox, for circuit: String, from sources: [AerialPhotoSource], sessionsThrough: Date? = nil,
        now: Date = Date()
    ) async throws -> AerialPhotoRecord {
        var record = AerialPhotoRecord(
            circuit: circuit, asked: box, fetched: now, sessionsThrough: through(sessionsThrough, for: circuit, box))
        let kept = store.record(for: circuit)
        let inHand = kept.flatMap { share(ofPhotoOf: $0, for: box) }
        let said = try await ask(sources, for: box, beating: inHand ?? 0)
        let (failed, wantingKey) = (said.failed, said.refused + said.keyless)
        let isOwnSourceSilent =
            kept.map { store.hasPicture(of: $0) && (failed + wantingKey).contains($0.source) } ?? false
        if let best = said.best, best.isWhole || inHand != nil || !isOwnSourceSilent {
            record.source = best.source.id
            record.noteUnanswered(best.isWhole ? [] : failed, at: now)
            record.wantingKey = best.isWhole || wantingKey.isEmpty ? nil : wantingKey
            // A photo without its year is still the photo.
            if case .imageServer = best.source.service {
                let link = AerialPhotoLookup.yearURL(for: box, from: best.source)
                record.year = (try? await answer(from: link, of: best.source))
                    .flatMap { try? AerialPhotoLookup.parseYear($0) }
            }
            return try store.save(record, picture: best.data, extent: best.extent)
        }
        if inHand != nil {
            return try store.noteUnanswered(
                failed, wantingKey: wantingKey.isEmpty ? nil : wantingKey, through: record.sessionsThrough,
                at: now, for: circuit)
        }
        record.noteNoPhoto(from: said.none, failed: failed, at: now, after: kept)
        if let failure = said.failure {
            if !said.none.isEmpty, kept?.hasPhoto != true { _ = try? store.saveNone(record) }
            throw failure
        }
        guard !said.none.isEmpty else { throw AerialPhotoLookup.Failure.unreadable }
        return try store.saveNone(record)
    }

    /// Which sessions the new photo has been held against: those given, and those the circuit's photo had
    /// been, when the new one takes in all it was asked for. Replay gives none, as its laps may be of no
    /// session in the logbook. A record of no photo, or whose picture is gone, vouches for none.
    private func through(_ given: Date?, for circuit: String, _ box: GeoBox) -> Date? {
        guard let kept = store.record(for: circuit), store.hasPicture(of: kept), box.contains(kept.asked) else {
            return given
        }
        return [given, kept.sessionsThrough].compactMap(\.self).max()
    }

    /// How much of `box` the circuit's photo shows, to hold others against, when it is one of that very box.
    private func share(ofPhotoOf record: AerialPhotoRecord, for box: GeoBox) -> Double? {
        guard record.asked == box, let image = store.photo(for: record.circuit)?.background.image else { return nil }
        let service = AerialPhotoSource.named(record.source)?.service
        let (shown, pixels) = Self.shown(in: PicturePixels(image, maximumSide: 256), from: service)
        return Double(shown) / Double(max(pixels, 1))
    }

    // MARK: - One source

    private func picture(of box: GeoBox, from source: AerialPhotoSource) async throws -> Found {
        switch source.service {
        case .imageServer:
            let link = AerialPhotoLookup.pictureURL(for: box, from: source)
            let picture = try AerialPhotoLookup.parsePicture(try await answer(from: link, of: source), from: source)
            let data = try await answer(from: picture.url, of: source)
            guard let image = AerialPhotoStore.image(from: data) else { throw AerialPhotoLookup.Failure.unreadable }
            return found(image, as: data, over: picture.extent, from: source)
        case .webMap(let version, let layer):
            return try await joined(of: box, from: source) {
                AerialPhotoLookup.mapURL(for: $0, version: version, layer: layer, from: source)
            }
        case .mapServer:
            return try await joined(of: box, from: source) { AerialPhotoLookup.exportURL(for: $0, from: source) }
        case .tiles(let tiles):
            return try await photo(of: box, from: source, in: tiles)
        }
    }

    /// The picture of a service that answers with one, asked for in as many pieces as it takes, one at a time.
    private func joined(
        of box: GeoBox, from source: AerialPhotoSource, at url: (AerialPhotoLookup.Piece) -> URL
    ) async throws -> Found {
        var parts: [PictureParts.Part] = []
        var sent = Data()
        for piece in AerialPhotoLookup.pieces(of: box, from: source) {
            sent = try await answer(from: url(piece), of: source)
            parts.append(try Self.part(piece, in: sent))
        }
        if parts.count == 1, let only = parts.first {
            return found(only.image, as: sent, over: box, from: source)
        }
        guard let whole = PictureParts.join(parts), let data = PictureParts.jpeg(whole) else {
            throw AerialPhotoLookup.Failure.unreadable
        }
        return found(whole, as: data, over: box, from: source)
    }

    /// What is not the picture asked for is a message, or would lie somewhere else than it should.
    private static func part(_ piece: AerialPhotoLookup.Piece, in data: Data) throws -> PictureParts.Part {
        guard let image = AerialPhotoStore.image(from: data), image.width == piece.width,
            image.height == piece.height
        else { throw AerialPhotoLookup.Failure.unreadable }
        return .init(piece: piece, image: image)
    }

    /// How many tiles are asked for at once: fewer than a browser showing the same map asks for.
    static let tilesAtOnce = 4
    /// How many zooms are asked before a place whose tiles are missing has no photo.
    static let zoomsTried = 3

    /// The picture made of a service's tiles. Where so many are missing that the rest are no photo, the place may
    /// have some one zoom coarser, and after that another: a service need not go as far in everywhere.
    private func photo(
        of box: GeoBox, from source: AerialPhotoSource, in tiles: AerialPhotoTiles
    ) async throws -> Found {
        var grid = AerialPhotoTileGrid(covering: box, of: tiles)
        var tried = 1
        while true {
            let asked = grid
            let parts = try await self.parts(asked.tiles, of: source) {
                AerialPhotoLookup.tileURL(for: $0, at: asked.zoom, as: tiles, from: source)
            }
            guard let whole = TilePicture.picture(of: box, from: parts, on: asked),
                let data = PictureParts.jpeg(whole)
            else { throw AerialPhotoLookup.Failure.unreadable }
            let found = found(whole, as: data, over: box, from: source)
            guard found.isNone, parts.count < asked.tiles.count, tried < Self.zoomsTried,
                asked.zoom > tiles.zooms.lowerBound
            else { return found }
            tried += 1
            grid = AerialPhotoTileGrid(covering: box, of: tiles, finest: asked.zoom - 1)
        }
    }

    /// The tiles there are. One the service has not got is ground with no photo; one that fails, and again when
    /// it is asked for once more, fails them all, and the rest are not asked for.
    private func parts(
        _ tiles: [AerialPhotoTileGrid.Tile], of source: AerialPhotoSource, at url: (AerialPhotoTileGrid.Tile) -> URL
    ) async throws -> [PictureParts.Part] {
        try await withThrowingTaskGroup(of: PictureParts.Part?.self) { group in
            var parts: [PictureParts.Part] = []
            for (index, tile) in tiles.enumerated() {
                if index >= Self.tilesAtOnce, case let part?? = try await group.next() { parts.append(part) }
                let address = url(tile)
                group.addTask { try await part(tile.piece, at: address, of: source) }
            }
            for try await case let part? in group { parts.append(part) }
            return parts
        }
    }

    /// One tile; `nil` where there is none, which is a plain 404. Of some hundreds one is likelier to be lost on the
    /// way than one picture is, so it is asked for once more whatever went wrong, but for a refused key.
    private func part(
        _ piece: AerialPhotoLookup.Piece, at url: URL, of source: AerialPhotoSource
    ) async throws -> PictureParts.Part? {
        func once() async throws -> PictureParts.Part? {
            let (data, status) = try await send(url, to: source)
            if status == 404 { return nil }
            guard status == 200 else { throw Failure.answer(status) }
            return try Self.part(piece, in: data)
        }
        do {
            return try await once()
        } catch Failure.keyRefused {
            throw Failure.keyRefused
        } catch {
            // Nor is it asked for again when another tile has failed them all.
            try Task.checkCancellation()
            try await Task.sleep(for: pause)
            return try await once()
        }
    }

    private func found(
        _ image: CGImage, as data: Data, over extent: GeoBox, from source: AerialPhotoSource
    ) -> Found {
        // A few hundred pixels a side tell whether anything is in it.
        let (shown, pixels) = Self.shown(in: PicturePixels(image, maximumSide: 256), from: source.service)
        return Found(source: source, data: data, extent: extent, shown: shown, pixels: pixels)
    }

    /// How many of the pixels show the ground. With no memory for them, it is a photo.
    private static func shown(
        in pixels: PicturePixels?, from service: AerialPhotoSource.Service?
    ) -> (shown: Int, of: Int) {
        guard let pixels else { return (1, 1) }
        let shown =
            switch service {
            // Transparent where there is no photo.
            case .imageServer: pixels.opaqueCount
            // An ArcGIS map's JPEG has 253 for white.
            case .mapServer: pixels.opaqueNotWhiteCount(white: 252)
            case .webMap, .tiles, nil: pixels.opaqueNotWhiteCount()
            }
        return (shown, pixels.width * pixels.height)
    }

    /// The answer's body. The USGS has been seen to fail with a 502 and answer seconds later, so an
    /// error of a service's own is tried once more.
    private func answer(from url: URL, of source: AerialPhotoSource) async throws -> Data {
        var (data, status) = try await send(url, to: source)
        if (500..<600).contains(status) {
            try await Task.sleep(for: pause)
            (data, status) = try await send(url, to: source)
        }
        guard status == 200 else { throw Failure.answer(status) }
        return data
    }

    /// Asks `source`, with the driver's key where it wants one.
    private func send(_ url: URL, to source: AerialPhotoSource) async throws -> Answer {
        let answer = try await load(try AerialPhotoRequest.request(to: url, of: source, with: keys[source.id]))
        if source.key?.isRefusal(status: answer.status, answer.data) == true { throw Failure.keyRefused }
        return answer
    }
}

// MARK: - One source after another

extension AerialPhotoFetcher {
    /// What the sources said of a box.
    private struct Said {
        /// The picture that shows most, when it shows more than there was.
        var best: Found?
        /// By id: those with no photo there, those that refused their key and those there is no key for.
        var none: [String] = []
        var refused: [String] = []
        var keyless: [String] = []
        /// Those that could not be reached or did not answer the question.
        var failed: [String] = []
        /// What to throw when there is no photo.
        var failure: (any Error)?
    }

    /// Asks the sources in order until one shows the whole place. `share` is how much of it there is a photo of.
    private func ask(_ sources: [AerialPhotoSource], for box: GeoBox, beating share: Double) async throws -> Said {
        var said = Said()
        for source in sources {
            guard source.key == nil || keys[source.id] != nil else {
                said.keyless.append(source.id)
                continue
            }
            do {
                let found = try await picture(of: box, from: source)
                if found.isNone {
                    said.none.append(source.id)
                } else if found.share > said.best?.share ?? share {
                    said.best = found
                }
                if found.isWhole { break }
            } catch is CancellationError {
                throw CancellationError()
            } catch Failure.keyRefused {
                said.refused.append(source.id)
            } catch {
                said.failure = said.failure ?? error
                said.failed.append(source.id)
            }
        }
        if !said.refused.isEmpty { said.failure = KeyRefused(sources: said.refused) }
        return said
    }
}
