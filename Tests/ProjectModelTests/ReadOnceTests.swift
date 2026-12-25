import Foundation
import Synchronization
import Testing

@testable import ProjectModel

/// #932: a day's log takes minutes to measure, so it is measured once, whoever asks and however often.
@Suite("Reading a thing once (#932)")
@MainActor struct ReadOnceTests {
    /// Counts the readings, and holds each until it is let go.
    final class Reading: Sendable {
        let count = Mutex(0)
        let isLetGo = Mutex(false)
        let wasStopped = Mutex(false)

        func read(_ value: Int?) -> Int? {
            count.withLock { $0 += 1 }
            while !isLetGo.withLock({ $0 }) {
                if Task.isCancelled {
                    wasStopped.withLock { $0 = true }
                    return value
                }
                usleep(1_000)
            }
            return value
        }

        func letGo() { isLetGo.withLock { $0 = true } }
        var times: Int { count.withLock { $0 } }

        func hasBegun() async {
            while times == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        }
    }

    @Test(.timeLimit(.minutes(1))) func whoeverAsksMeanwhileWaitsForTheOneUnderWay() async {
        let (reads, reading) = (ReadOnce<String, Int>(), Reading())
        let first = Task { await reads.value(for: "a") { reading.read(7) } }
        await reading.hasBegun()
        let second = Task { await reads.value(for: "a") { reading.read(8) } }
        await Task.yield()
        // Whoever began it going away is no reason to begin again.
        first.cancel()
        reading.letGo()
        #expect(await second.value == 7)
        #expect(await reads.value(for: "a") { reading.read(9) } == 7, "kept")
        #expect(reading.times == 1)
        #expect(await reads.value(for: "b") { reading.read(9) } == 9)
    }

    @Test func whatCouldNotBeReadIsTriedAgain() async {
        let reads = ReadOnce<String, Int>()
        #expect(await reads.value(for: "a") { nil } == nil)
        #expect(await reads.value(for: "a") { 1 } == 1)
        reads.keep(2, for: "a")
        #expect(await reads.value(for: "a") { 3 } == 2)
    }

    @Test(.timeLimit(.minutes(1))) func oneThatIsStoppedIsToldAndNotKept() async {
        let (reads, reading, other) = (ReadOnce<String, Int>(), Reading(), Reading())
        let stopped = Task { await reads.value(for: "a") { reading.read(7) } }
        let going = Task { await reads.value(for: "b") { other.read(8) } }
        await reading.hasBegun()
        await other.hasBegun()
        reads.stop(except: "b")
        #expect(await stopped.value == nil)
        #expect(reading.wasStopped.withLock { $0 })
        other.letGo()
        #expect(await going.value == 8)
        #expect(await reads.value(for: "a") { 9 } == 9)
        #expect(!other.wasStopped.withLock { $0 })
    }
}
