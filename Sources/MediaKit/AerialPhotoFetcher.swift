import CoreGraphics
import Foundation
import ProjectModel
import RenderKit

/// Asks the sources that may have a circuit's photo for it and keeps the answer (#918, #942). `load` is the
/// request itself — the app's, or a test's that sends nothing — so what is asked, tried again and kept is
/// tested without one.
public struct AerialPhotoFetcher: Sendable {
    public typealias Answer = (data: Data, status: Int)

    public enum Failure: Error, Equatable { case answer(Int) }

    let store: AerialPhotoStore
    let load: @Sendable (URL) async throws -> Answer
    /// How long to wait before the one more try that a server's own error gets.
    let pause: Duration

    public init(
        store: AerialPhotoStore, pause: Duration = .seconds(2), load: @escaping @Sendable (URL) async throws -> Answer
    ) {
        self.store = store
        self.pause = pause
        self.load = load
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
            case .webMap: AerialPhotoLookup.isMostlyMissing(shown: shown, of: pixels)
            }
        }
        var isWhole: Bool { AerialPhotoLookup.isWhole(shown: shown, of: pixels) }
    }

    /// The photo of `box` for `circuit`, fetched and kept, or a record kept that there is none there.
    ///
    /// The `sources` are asked in order until one has a picture that shows the whole place. When none has, the
    /// one that shows most is kept, as at a state's border. Throws when a source that might have had a better
    /// one could not be reached or did not answer the question; no photo is kept then, and one the circuit had
    /// stays. That the others had none is remembered, so that they are not asked again with it.
    @discardableResult
    public func fetch(
        _ box: GeoBox, for circuit: String, from sources: [AerialPhotoSource], sessionsThrough: Date? = nil,
        now: Date = Date()
    ) async throws -> AerialPhotoRecord {
        var record = AerialPhotoRecord(
            circuit: circuit, asked: box, fetched: now, sessionsThrough: through(sessionsThrough, for: circuit, box))
        var best: Found?
        var none: [AerialPhotoSource] = []
        var failure: (any Error)?
        for source in sources {
            do {
                let found = try await picture(of: box, from: source)
                if found.isNone {
                    none.append(source)
                } else if found.shown > best?.shown ?? 0 {
                    best = found
                }
                if found.isWhole { break }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = failure ?? error
            }
        }
        if let best, failure == nil || best.isWhole {
            record.source = best.source.id
            // A photo without its year is still the photo.
            if case .imageServer = best.source.service,
                let years = try? await answer(from: AerialPhotoLookup.yearURL(for: box, from: best.source))
            {
                record.year = try? AerialPhotoLookup.parseYear(years)
            }
            return try store.save(record, picture: best.data, extent: best.extent)
        }
        let kept = store.record(for: circuit)
        record.noteNoPhoto(from: none.map(\.id), at: now, after: kept)
        if let failure {
            if !none.isEmpty, kept?.hasPhoto != true { _ = try? store.saveNone(record) }
            throw failure
        }
        guard !none.isEmpty else { throw AerialPhotoLookup.Failure.unreadable }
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

    // MARK: - One source

    private func picture(of box: GeoBox, from source: AerialPhotoSource) async throws -> Found {
        switch source.service {
        case .imageServer:
            let link = AerialPhotoLookup.pictureURL(for: box, from: source)
            let picture = try AerialPhotoLookup.parsePicture(try await answer(from: link), from: source)
            let data = try await answer(from: picture.url)
            guard let image = AerialPhotoStore.image(from: data) else { throw AerialPhotoLookup.Failure.unreadable }
            // Transparent where there is no photo.
            return found(image, as: data, over: picture.extent, from: source) { $0.opaqueCount }
        case .webMap(let version, let layer):
            var parts: [PictureParts.Part] = []
            var sent = Data()
            for piece in AerialPhotoLookup.pieces(of: box, from: source) {
                sent = try await answer(
                    from: AerialPhotoLookup.mapURL(for: piece, version: version, layer: layer, from: source))
                // What is not the picture asked for is a message, or would lie somewhere else than it should.
                guard let image = AerialPhotoStore.image(from: sent), image.width == piece.width,
                    image.height == piece.height
                else { throw AerialPhotoLookup.Failure.unreadable }
                parts.append(.init(piece: piece, image: image))
            }
            if parts.count == 1, let only = parts.first {
                return found(only.image, as: sent, over: box, from: source) { $0.opaqueNotWhiteCount }
            }
            guard let whole = PictureParts.join(parts), let data = PictureParts.jpeg(whole) else {
                throw AerialPhotoLookup.Failure.unreadable
            }
            return found(whole, as: data, over: box, from: source) { $0.opaqueNotWhiteCount }
        }
    }

    private func found(
        _ image: CGImage, as data: Data, over extent: GeoBox, from source: AerialPhotoSource,
        showing count: (PicturePixels) -> Int
    ) -> Found {
        // A few hundred pixels a side tell whether anything is in it. With no memory for them, it is a photo.
        let pixels = PicturePixels(image, maximumSide: 256)
        return Found(
            source: source, data: data, extent: extent, shown: pixels.map(count) ?? 1,
            pixels: pixels.map { $0.width * $0.height } ?? 1)
    }

    /// The answer's body. The USGS has been seen to fail with a 502 and answer seconds later, so an
    /// error of a service's own is tried once more.
    private func answer(from url: URL) async throws -> Data {
        var (data, status) = try await load(url)
        if (500..<600).contains(status) {
            try await Task.sleep(for: pause)
            (data, status) = try await load(url)
        }
        guard status == 200 else { throw Failure.answer(status) }
        return data
    }
}
