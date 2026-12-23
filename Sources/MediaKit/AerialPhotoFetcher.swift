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
        /// The account the driver's key belongs to has no requests left for now.
        case spent
        /// As many requests have been made on the driver's account as one picture may take.
        case tooMany
    }

    /// There was no photo, and these sources refused the key they were asked with: they neither have none nor failed
    /// to answer.
    public struct KeyRefused: Error, Equatable {
        public let sources: [String]
    }

    let store: AerialPhotoStore
    private let asker: AerialPhotoAsker
    /// The request itself.
    var load: @Sendable (URLRequest) async throws -> Answer { asker.load }

    public init(
        store: AerialPhotoStore, keys: [String: AerialPhotoKey], pause: Duration = .seconds(2),
        load: @escaping @Sendable (URLRequest) async throws -> Answer
    ) {
        self.store = store
        asker = AerialPhotoAsker(keys: keys, pause: pause, load: load)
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
    /// A company's satellite pictures, which are not to be kept, are never asked for here.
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
        let said = try await asker.ask(sources.filter { $0.measuringOnly == nil }, for: box, beating: inHand ?? 0)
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
                record.year = (try? await asker.answer(from: link, of: best.source))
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
        let (shown, pixels) = AerialPhotoAsker.shown(in: PicturePixels(image, maximumSide: 256), from: service)
        return Double(shown) / Double(max(pixels, 1))
    }
}
