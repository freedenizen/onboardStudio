import Foundation
import Testing

@testable import ProjectModel

/// A reopened project comes back with its playhead where it was left (#820), from memory kept
/// outside the project.
@Suite("Where the playhead was left (#820)")
struct PlayheadMemoryTests {
    private func memory(limit: Int = 100) -> (PlayheadMemory, String) {
        let suite = "playhead-memory-\(UUID().uuidString)"
        return (PlayheadMemory(suiteName: suite, limit: limit), suite)
    }

    private func project(_ name: String) -> URL { URL(fileURLWithPath: "/Projects/\(name).onboardproj") }

    @Test func aProjectComesBackWhereItWasLeft() {
        let (memory, suite) = memory()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        #expect(memory.time(for: project("A")) == nil)
        memory.remember(83.5, for: project("A"))
        memory.remember(12, for: project("B"))
        #expect(memory.time(for: project("A")) == 83.5)
        #expect(memory.time(for: project("B")) == 12)
        // The same file by another spelling of its path.
        #expect(memory.time(for: URL(fileURLWithPath: "/Projects/./A.onboardproj")) == 83.5)
        memory.remember(90, for: project("A"))
        #expect(memory.time(for: project("A")) == 90)
    }

    @Test func leftAtTheStartIsForgotten() {
        let (memory, suite) = memory()
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        memory.remember(40, for: project("A"))
        memory.remember(0, for: project("A"))
        #expect(memory.time(for: project("A")) == nil)
        memory.remember(.nan, for: project("B"))
        #expect(memory.time(for: project("B")) == nil)
    }

    @Test func theProjectsUsedLongestAgoAreLetGo() {
        let (memory, suite) = memory(limit: 3)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        for (index, name) in ["A", "B", "C", "D"].enumerated() {
            memory.remember(Double(index + 1), for: project(name))
        }
        #expect(memory.time(for: project("A")) == nil)
        #expect(memory.time(for: project("B")) == 2)
        // Remembered again, A is the newest; B goes next.
        memory.remember(5, for: project("A"))
        #expect(memory.time(for: project("B")) == nil)
        #expect(memory.time(for: project("D")) == 4)
    }
}
