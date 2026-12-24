import Foundation
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #973: the attribute window and the next-step bar read the channel summaries on every redraw, so
/// a session's channels are measured when it is loaded, once, and again only when they change.
@Suite("Channel summaries are measured once (#973)")
struct ChannelSummariesTests {
    /// Counts the sessions measured.
    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var measured = 0
        var count: Int { lock.withLock { measured } }
        func add() { lock.withLock { measured += 1 } }
    }

    /// A folder with a project's data files in it, all invented, gone when the test is.
    final class Folder {
        let url = FileManager.default.temporaryDirectory.appending(path: "summaries-\(UUID().uuidString)")
        var location: ProjectLocation { ProjectLocation(url.appending(path: "x.onboardproj")) }

        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }

        /// A log whose engine speed climbs from 1,000 to `top`.
        func input(_ name: String, top: Double) throws -> Input {
            let rows = (0...50).map { "\(Double($0) / 10),\($0),\(1000 + (top - 1000) * Double($0) / 50)" }
            let file = url.appending(path: name)
            try (["time (s),speed (km/h),rpm"] + rows).joined(separator: "\n")
                .write(to: file, atomically: true, encoding: .utf8)
            return Input(label: name, source: MediaReference(path: file.path), kind: .data(DataInputSettings()))
        }

        func load(_ inputs: [Input], reusing previous: ProjectCompiler.LoadedProject? = nil) async throws
            -> ProjectCompiler.LoadedProject
        {
            try await ProjectCompiler.load(
                Project(inputs: inputs), location: location, reusing: previous, globalAttributeMappings: .init())
        }
    }

    static func top(_ identifier: String, of input: Input, in loaded: ProjectCompiler.LoadedProject) -> Double? {
        loaded.channelSummaries[input.id]?.first { $0.identifier == identifier }?.maxValue
    }

    static func measuring<T>(_ work: (Counter) async throws -> T) async rethrows -> T {
        let counter = Counter()
        let onMeasure: @Sendable () -> Void = { counter.add() }
        return try await ChannelMeasurement.$onMeasure.withValue(onMeasure) { try await work(counter) }
    }

    @Test func readingThemMeasuresNothingMore() async throws {
        let folder = try Folder()
        let input = try folder.input("a.csv", top: 6000)
        try await Self.measuring { counter in
            let loaded = try await folder.load([input])
            for _ in 0..<20 { #expect(Self.top("rpm", of: input, in: loaded) == 6000) }
            #expect(counter.count == 1, "measured when it was loaded, and by no read")
        }
    }

    @Test func anEditThatReadsNoFileAgainMeasuresNothing() async throws {
        let folder = try Folder()
        let first = try folder.input("a.csv", top: 6000)
        let second = try folder.input("b.csv", top: 7000)
        try await Self.measuring { counter in
            var loaded = try await folder.load([first])
            for _ in 0..<3 { loaded = try await folder.load([first], reusing: loaded) }
            #expect(counter.count == 1)

            loaded = try await folder.load([first, second], reusing: loaded)
            #expect(Self.top("rpm", of: first, in: loaded) == 6000)
            #expect(Self.top("rpm", of: second, in: loaded) == 7000)
            #expect(counter.count == 2, "only the file added is measured")

            loaded = try await folder.load([second], reusing: loaded)
            #expect(Array(loaded.channelSummaries.keys) == [second.id], "the file taken out leaves nothing behind")
            #expect(counter.count == 2)
        }
    }

    /// The same input, reading another file or another way: no range of the old data is left.
    @Test func dataReadAgainHaveTheirOwnRanges() async throws {
        let folder = try Folder()
        var input = try folder.input("a.csv", top: 6000)
        let other = try folder.input("b.csv", top: 7000)
        try await Self.measuring { counter in
            var loaded = try await folder.load([input])
            input.source = other.source
            loaded = try await folder.load([input], reusing: loaded)
            #expect(Self.top("rpm", of: input, in: loaded) == 7000)
            #expect(counter.count == 2)

            let mapping = AttributeMappingTable(["throttle": AttributeMapping(source: "rpm")])
            input.kind = .data(DataInputSettings(attributeMappings: mapping))
            loaded = try await folder.load([input], reusing: loaded)
            #expect(Self.top("throttle", of: input, in: loaded) == 7000)
            #expect(counter.count == 3)
        }
    }

    /// A session changed after the load, with no load to measure it, is never described by what was
    /// measured before.
    @Test func aSessionChangedByHandIsMeasuredAfresh() async throws {
        let folder = try Folder()
        let input = try folder.input("a.csv", top: 6000)
        var loaded = try await folder.load([input])
        loaded.sessions[input.id]?.add(
            Channel(role: .rpm, name: "rpm", unit: .none, times: [0, 1], values: [900, 5000]))
        #expect(Self.top("rpm", of: input, in: loaded) == 5000)
        loaded.sessions[input.id] = nil
        #expect(loaded.channelSummaries.isEmpty)
    }
}
