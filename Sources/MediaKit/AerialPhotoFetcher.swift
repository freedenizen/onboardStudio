import Foundation
import ProjectModel

/// Asks the USGS for a circuit's photo and keeps the answer (#918). `load` is the request itself — the
/// app's, or a test's that sends nothing — so what is asked, tried again and kept is tested without one.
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

    /// The photo of `box` for `circuit`, fetched and kept, or a record kept that there is none there.
    /// Throws when the service could not be reached or did not answer the question; nothing is kept
    /// then, and what the circuit had stays.
    @discardableResult
    public func fetch(
        _ box: GeoBox, for circuit: String, sessionsThrough: Date? = nil, now: Date = Date()
    ) async throws -> AerialPhotoRecord {
        let picture = try AerialPhotoLookup.parsePicture(try await answer(from: AerialPhotoLookup.pictureURL(for: box)))
        let data = try await answer(from: picture.url)
        guard let image = AerialPhotoStore.image(from: data) else { throw AerialPhotoLookup.Failure.unreadable }
        var record = AerialPhotoRecord(
            circuit: circuit, asked: box, fetched: now, sessionsThrough: through(sessionsThrough, for: circuit, box))
        // A few hundred pixels a side tell whether anything is in it.
        let pixels = PicturePixels(image, maximumSide: 256)
        if let pixels, AerialPhotoLookup.isBlank(opaque: pixels.opaqueCount, of: pixels.width * pixels.height) {
            return try store.saveNone(record)
        }
        // A photo without its year is still the photo.
        if let years = try? await answer(from: AerialPhotoLookup.yearURL(for: box)) {
            record.year = try? AerialPhotoLookup.parseYear(years)
        }
        return try store.save(record, picture: data, extent: picture.extent)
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

    /// The answer's body. The service has been seen to fail with a 502 and answer seconds later, so an
    /// error of its own is tried once more.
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
