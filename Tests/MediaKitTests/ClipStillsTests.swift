import AVFoundation
import CoreGraphics
import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// What a stand-in for a clip's file is asked, in order.
final class StillsLog: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String] = []
    var lines: [String] { lock.withLock { kept } }
    func add(_ line: String) { lock.withLock { kept.append(line) } }
}

/// A clip whose frames come when they are let go, one for each `release()`, until its reading is cancelled. It gives up
/// after five minutes, so that a reading nobody ends is a failure and not a run that hangs. No sooner: on CI, tests of
/// milliseconds have taken two minutes by the clock (#1022).
final class HeldStills: ClipStillReading {
    let duration: Double
    private let log: StillsLog
    private let gate = AsyncStream<Void>.makeStream()
    /// Two points by two, of no colour.
    static func image() throws -> CGImage {
        let context = CGContext(
            data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        return try #require(context?.makeImage())
    }

    init(_ log: StillsLog, duration: Double = 100) {
        (self.log, self.duration) = (log, duration)
        Task { [continuation = gate.continuation] in
            try? await Task.sleep(for: .seconds(300))
            continuation.finish()
        }
    }
    deinit { log.add("let go") }

    func release() { gate.continuation.yield() }

    func still(at seconds: Double) async throws -> CGImage {
        log.add("read \(Int(seconds))")
        var isReleased = false
        for await _ in gate.stream {
            isReleased = true
            break
        }
        if !isReleased, !Task.isCancelled { log.add("gave up \(Int(seconds))") }
        // A real one is some time in ending, too.
        if Task.isCancelled { await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value }
        log.add("ended \(Int(seconds))")
        try Task.checkCancellation()
        return try Self.image()
    }
}

/// #934: single pictures of a session's clips, the newest asked for first, and the files let go in the end.
@Suite("Pictures from a clip (#934)", .media)
@MainActor
struct ClipStillsTests {
    static let video = RecordingAssetTests.video
    static let turned = RecordingAssetTests.upsideDown

    static func caption(_ clip: ClipRecord) -> PictureCaption {
        let session = ClipLinesUp.session
        let clips = ClipsOnDrive([clip], of: ClipLinesUp.entry, session: session, stretch: 0...100, isLap: true)
        return PictureCaption(place: "the dot", clip: clips.clips[0], into: 0, isLap: true)
    }

    static func request(_ clip: ClipRecord, _ seconds: Double) -> ClipStills.Request {
        ClipStills.Request(clip: clip.id, seconds: seconds, caption: caption(clip))
    }

    static func waitUntil(_ isSo: () -> Bool) async {
        for _ in 0..<1000 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    static func asset(_ files: [URL]) async throws -> FileStills {
        try await FileStills(RecordingAsset.joined(files))
    }

    /// The grey of a few points of a picture, 0…255, from the top left.
    static func greys(_ image: CGImage, turned: Bool = false) throws -> [Int] {
        let (width, height) = (32, 18)
        var pixels = [UInt8](repeating: 0, count: width * height)
        let context = try #require(
            CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let read = pixels.map(Int.init)
        return turned ? read.reversed() : read
    }

    /// The frame as the camera recorded it, read apart from what is tested.
    static func untransformed(_ file: URL, at seconds: Double) async throws -> (image: CGImage, actualTime: CMTime) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 90_000))
    }

    static func difference(_ first: [Int], _ second: [Int]) -> Double {
        Double(zip(first, second).map { abs($0 - $1) }.reduce(0, +)) / Double(max(first.count, 1))
    }

    // MARK: - Real files

    @Test func theFrameIsThatOfTheMoment() async throws {
        let stills = try await Self.asset([Self.video])
        #expect(abs(stills.duration - 3) < 0.1)
        for seconds in [0.5, 1.23, 2.5] {
            let shown = try await Self.greys(stills.still(at: seconds))
            let wanted = try await Self.untransformed(Self.video, at: seconds)
            #expect(abs(wanted.actualTime.seconds - seconds) < 0.04)
            #expect(try Self.difference(shown, Self.greys(wanted.image)) < 2, "\(seconds)")
        }
        let (early, late) = try await (Self.greys(stills.still(at: 0.5)), Self.greys(stills.still(at: 2.5)))
        #expect(Self.difference(early, late) > 1)
    }

    @Test func aTurnedClipIsTheRightWayUp() async throws {
        let shown = try await Self.greys(Self.asset([Self.turned]).still(at: 0.5))
        let asRecorded = try await Self.untransformed(Self.turned, at: 0.5).image
        let turned = try Self.greys(asRecorded, turned: true)
        #expect(Self.difference(shown, turned) < 6, "\(Self.difference(shown, turned))")
        #expect(try Self.difference(shown, Self.greys(asRecorded)) > 10)
    }

    @Test func chaptersAreReadAsOne() async throws {
        let one = try await Self.greys(Self.asset([Self.video]).still(at: 0.5))
        let joined = try await Self.asset([Self.video, Self.video])
        #expect(abs(joined.duration - 6) < 0.2)
        let length = joined.duration / 2
        #expect(try await Self.difference(Self.greys(joined.still(at: length + 0.5)), one) < 2)
        let turned = try await Self.greys(Self.asset([Self.turned]).still(at: 0.5))
        let both = try await Self.asset([Self.turned, Self.turned])
        #expect(try await Self.difference(Self.greys(both.still(at: 0.5)), turned) < 6)
    }

    @Test func aFileThatIsGoneSaysSo() async throws {
        let stills = ClipStills()
        let gone = FileManager.default.temporaryDirectory.appending(path: "gone-\(UUID().uuidString).mp4").path
        #expect(await stills.open(RecordingAssetTests.clip(gone), mounting: false) == .failure(.fileMissing))
        let notes = RecordingAssetTests.fixtures.appendingPathComponent("README.md").path
        #expect(await stills.open(RecordingAssetTests.clip(notes), mounting: false) == .failure(.unreadable))
        let there = await stills.open(RecordingAssetTests.clip(Self.video.path), mounting: false)
        let seconds = try #require(try there?.get())
        #expect(abs(seconds - 3) < 0.1)
    }

    // MARK: - One at a time

    @Test func onlyTheNewestMomentAskedForIsRead() async {
        let log = StillsLog()
        let held = HeldStills(log)
        let stills = ClipStills { _, _ in held }
        var landed: [Double] = []
        stills.landed = { request, image in if image != nil { landed.append(request.seconds) } }
        let clip = RecordingAssetTests.clip("/v/A.MP4")
        stills.read(Self.request(clip, 1))
        #expect(await stills.open(clip, mounting: false) == .success(100))
        #expect(log.lines.isEmpty, "nothing is read before the clip is open")
        for second in 1...9 { stills.read(Self.request(clip, Double(second))) }
        await Self.waitUntil { !log.lines.isEmpty }
        for second in 10...20 { stills.read(Self.request(clip, Double(second))) }
        held.release()
        held.release()
        await Self.waitUntil { landed.count == 2 }
        #expect(landed == [9, 20], "the one being read is ended, and then the last")
        #expect(log.lines == ["read 9", "ended 9", "read 20", "ended 20"])
        // And the next after a rest.
        held.release()
        stills.read(Self.request(clip, 30))
        await Self.waitUntil { landed.count == 3 }
        #expect(landed == [9, 20, 30])
        await stills.close().value
    }

    @Test func closingStopsTheReading() async {
        let log = StillsLog()
        let stills = ClipStills { _, _ in HeldStills(log) }
        var landed = 0
        stills.landed = { _, _ in landed += 1 }
        let clip = RecordingAssetTests.clip("/v/A.MP4")
        _ = await stills.open(clip, mounting: false)
        stills.read(Self.request(clip, 1))
        await Self.waitUntil { !log.lines.isEmpty }
        stills.read(Self.request(clip, 2))
        await stills.close().value
        stills.read(Self.request(clip, 3))
        #expect(await stills.open(clip, mounting: false) == nil)
        await Self.waitUntil { log.lines.count == 3 }
        #expect(landed == 0 && log.lines == ["read 1", "ended 1", "let go"], "\(log.lines)")
    }

    /// Closed while the file is still being opened, it is not kept.
    @Test func aClipOpenedTooLateIsLetGo() async {
        let log = StillsLog()
        let gate = AsyncStream<Void>.makeStream()
        let stills = ClipStills { _, _ in
            log.add("opening")
            for await _ in gate.stream { break }
            return HeldStills(log)
        }
        let opening = Task { await stills.open(RecordingAssetTests.clip("/v/A.MP4"), mounting: false) }
        await Self.waitUntil { !log.lines.isEmpty }
        await stills.close().value
        gate.continuation.yield()
        #expect(await opening.value == nil)
        await Self.waitUntil { log.lines.count == 2 }
        #expect(log.lines == ["opening", "let go"])
    }

    @Test func aStillBeingReadEndsBeforeTheFileIsLetGo() async {
        let log = StillsLog()
        let stills = ClipStills { _, _ in HeldStills(log) }
        var landed = 0
        stills.landed = { _, _ in landed += 1 }
        let clip = RecordingAssetTests.clip("/v/A.MP4")
        _ = await stills.open(clip, mounting: false)
        stills.read(Self.request(clip, 7))
        await Self.waitUntil { !log.lines.isEmpty }
        await stills.close().value
        #expect(log.lines.prefix(2) == ["read 7", "ended 7"], "closed with a frame still being read")
        await Self.waitUntil { log.lines.count == 3 }
        #expect(log.lines == ["read 7", "ended 7", "let go"])
        #expect(landed == 0)
    }
}
