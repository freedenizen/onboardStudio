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
        var share: Double { Double(shown) / Double(max(pixels, 1)) }
        var isWhole: Bool { AerialPhotoLookup.isWhole(shown: shown, of: pixels) }
    }

    /// The photo of `box` for `circuit`, fetched and kept, or a record kept that there is none there.
    ///
    /// The `sources` are asked in order until one has a picture that shows the whole place. When none has, the
    /// one that shows most is kept, as at a state's border: the one the circuit has too, when it is of this very
    /// box. A source that could not be reached or did not answer the question is noted with it, to be asked
    /// again. Throws when there was no photo and one did not answer. That the others had none is remembered, so
    /// that they are not asked again with it.
    ///
    /// A photo the circuit had of less than this box stays, and this throws, when its own source did not answer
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
        var best: Found?
        var none: [AerialPhotoSource] = []
        var failed: [AerialPhotoSource] = []
        var failure: (any Error)?
        for source in sources {
            do {
                let found = try await picture(of: box, from: source)
                if found.isNone {
                    none.append(source)
                } else if found.share > best?.share ?? inHand ?? 0 {
                    best = found
                }
                if found.isWhole { break }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = failure ?? error
                failed.append(source)
            }
        }
        let isOwnSourceSilent = kept.map { store.hasPicture(of: $0) && failed.map(\.id).contains($0.source) } ?? false
        if let best, best.isWhole || inHand != nil || !isOwnSourceSilent {
            record.source = best.source.id
            record.noteUnanswered(best.isWhole ? [] : failed.map(\.id), at: now)
            // A photo without its year is still the photo.
            if case .imageServer = best.source.service,
                let years = try? await answer(from: AerialPhotoLookup.yearURL(for: box, from: best.source))
            {
                record.year = try? AerialPhotoLookup.parseYear(years)
            }
            return try store.save(record, picture: best.data, extent: best.extent)
        }
        if inHand != nil {
            return try store.noteUnanswered(
                failed.map(\.id), through: record.sessionsThrough, at: now, for: circuit)
        }
        record.noteNoPhoto(from: none.map(\.id), failed: failed.map(\.id), at: now, after: kept)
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
            let picture = try AerialPhotoLookup.parsePicture(try await answer(from: link), from: source)
            let data = try await answer(from: picture.url)
            guard let image = AerialPhotoStore.image(from: data) else { throw AerialPhotoLookup.Failure.unreadable }
            return found(image, as: data, over: picture.extent, from: source)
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
                return found(only.image, as: sent, over: box, from: source)
            }
            guard let whole = PictureParts.join(parts), let data = PictureParts.jpeg(whole) else {
                throw AerialPhotoLookup.Failure.unreadable
            }
            return found(whole, as: data, over: box, from: source)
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
        // Transparent from an image server where there is no photo.
        let shown = service == .imageServer ? pixels.opaqueCount : pixels.opaqueNotWhiteCount
        return (shown, pixels.width * pixels.height)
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
