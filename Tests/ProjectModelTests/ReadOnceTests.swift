import Foundation
import Synchronization
import Testing

@testable import ProjectModel

/// #932: a day's log takes minutes to measure, so it is measured once, whoever asks and however often.
///
/// Nothing here waits for time to pass, unless it fails: a reading says when it has begun and goes on when
/// it is let go.
@Suite("Reading a thing once (#932)")
@MainActor struct ReadOnceTests {
    /// Opened once; whoever waits, before or after, goes on. One that is never opened fails the test after a
    /// while, rather than hold it for ever.
    final class Gate: Sendable {
        private let state = Mutex((isOpen: false, waiting: [UUID: CheckedContinuation<Bool, Never>]()))

        func open() {
            let waiting = state.withLock { state in
                state.isOpen = true
                defer { state.waiting = [:] }
                return state.waiting
            }
            for one in waiting.values { one.resume(returning: true) }
        }

        func wait(sourceLocation: SourceLocation = #_sourceLocation) async {
            let id = UUID()
            let givingUp = Task.detached { [self] in
                guard (try? await Task.sleep(for: .seconds(30))) != nil else { return }
                state.withLock { $0.waiting.removeValue(forKey: id) }?.resume(returning: false)
            }
            defer { givingUp.cancel() }
            let wasOpened = await withCheckedContinuation { continuation in
                let isOpen = state.withLock { state in
                    if !state.isOpen { state.waiting[id] = continuation }
                    return state.isOpen
                }
                if isOpen { continuation.resume(returning: true) }
            }
            if !wasOpened { Issue.record("What was waited for never came", sourceLocation: sourceLocation) }
        }
    }

    /// A reading that is held until it is let go, or told to stop when `endsWhenStopped`.
    final class Reading: Sendable {
        let begun = Gate()
        let letGo = Gate()
        let stopped = Gate()
        let count = Mutex(0)
        let endsWhenStopped: Bool

        init(endsWhenStopped: Bool = true) { self.endsWhenStopped = endsWhenStopped }

        func read(_ value: Int?) async -> Int? {
            count.withLock { $0 += 1 }
            begun.open()
            await withTaskCancellationHandler {
                await letGo.wait()
            } onCancel: {
                stopped.open()
                if endsWhenStopped { letGo.open() }
            }
            return value
        }

        var times: Int { count.withLock { $0 } }
    }

    @Test func whoeverAsksMeanwhileWaitsForTheOneUnderWay() async {
        let (reads, reading) = (ReadOnce<String, Int>(), Reading())
        let first = Task { await reads.value(for: "a") { await reading.read(7) } }
        await reading.begun.wait()
        // Whoever began it going away is no reason to begin again.
        first.cancel()
        let second = Task {
            // It asks before anything else can run here: `value` begins on this actor.
            defer { #expect(reading.times == 1) }
            reading.letGo.open()
            return await reads.value(for: "a") { await reading.read(8) }
        }
        #expect(await second.value == 7)
        #expect(await first.value == 7)
        #expect(await reads.value(for: "a") { await reading.read(9) } == 7, "kept")
        #expect(reading.times == 1)
        #expect(await reads.value(for: "b") { await reading.read(9) } == 9)
    }

    @Test func whatCouldNotBeReadIsTriedAgain() async {
        let reads = ReadOnce<String, Int>()
        #expect(await reads.value(for: "a") { nil } == nil)
        #expect(await reads.value(for: "a") { 1 } == 1)
        reads.keep(2, for: "a")
        #expect(await reads.value(for: "a") { 3 } == 2)
    }

    @Test func oneThatIsStoppedIsToldAndNotKept() async {
        let (reads, reading, other) = (ReadOnce<String, Int>(), Reading(), Reading())
        let stopped = Task { await reads.value(for: "a") { await reading.read(7) } }
        let going = Task { await reads.value(for: "b") { await other.read(8) } }
        await reading.begun.wait()
        await other.begun.wait()
        reads.stop(except: "b")
        await reading.stopped.wait()
        #expect(await stopped.value == nil)
        other.letGo.open()
        #expect(await going.value == 8)
        #expect(await reads.value(for: "a") { 9 } == 9)
    }

    /// A file is parsed to its end whether or not it is still wanted: the next reading of it waits.
    @Test func oneBegunAgainWaitsForTheOneThatWasStopped() async {
        let (reads, reading) = (ReadOnce<String, Int>(), Reading(endsWhenStopped: false))
        let first = Task { await reads.value(for: "a") { await reading.read(7) } }
        await reading.begun.wait()
        reads.stop()
        let order = Mutex<[String]>([])
        let asked = Gate()
        let second = Task {
            // Nothing else runs on this actor between here and the reading being under way.
            asked.open()
            return await reads.value(for: "a") {
                order.withLock { $0.append("second") }
                return 8
            }
        }
        await asked.wait()
        await reading.stopped.wait()
        order.withLock { $0.append("first ends") }
        reading.letGo.open()
        #expect(await first.value == nil)
        #expect(await second.value == 8)
        #expect(order.withLock { $0 } == ["first ends", "second"])
        #expect(await reads.value(for: "a") { 9 } == 8, "kept")
    }

    /// `Task.isCancelled` in a detached task is that task's own, which nobody cancels.
    @Test func workOffTheMainThreadIsToldWhenItsCallerIsCancelled() async {
        let reading = Reading()
        let caller = Task {
            await offMainThread { () -> Bool in
                _ = await reading.read(1)
                return Task.isCancelled
            }
        }
        await reading.begun.wait()
        caller.cancel()
        #expect(await caller.value)
        #expect(await offMainThread { Task.isCancelled } == false)
    }
}
