import Foundation

/// What was asked of a video while it was being read, to be done after (#933): one for each file, the last one
/// asked, in the order the files were first asked about.
public struct AwaitedAnswers<Answer> {
    private var waiting: [(file: InputID, answer: Answer)] = []

    public init() {}

    public mutating func wait(_ answer: Answer, for file: InputID) {
        if let index = waiting.firstIndex(where: { $0.file == file }) {
            waiting[index].answer = answer
        } else {
            waiting.append((file, answer))
        }
    }

    public mutating func next() -> (file: InputID, answer: Answer)? {
        waiting.isEmpty ? nil : waiting.removeFirst()
    }

    public var isEmpty: Bool { waiting.isEmpty }

    /// Drops what waits for a file that is no longer in the video, or that is not `offered` to follow any more.
    /// Whether one of them is of a file still there, whose driver is to be told that nothing was done.
    public mutating func dropUnoffered(in project: Project, offered: Set<InputID>) -> Bool {
        let gone = waiting.filter { !offered.contains($0.file) || project.input($0.file) == nil }.map(\.file)
        waiting.removeAll { gone.contains($0.file) }
        return gone.contains { project.input($0) != nil }
    }
}

/// The session's files just added that are read with a mapping of the video's, and are still to be named.
public struct PassedOverFiles {
    private var labels: [String] = []

    public init() {}

    /// Called for a file just added, once it is known which session it is, if any.
    public mutating func note(_ id: InputID, in project: Project, isArchive: Bool) {
        guard let input = project.input(id), project.passesOverLogbook(id, isArchive: isArchive) else { return }
        labels.append(input.label)
    }

    /// The status line with them named after what it says; `nil` when there is nothing to add. They are named
    /// once. `isUnreadable` as in `MappingWording.passesOver`.
    public mutating func line(after status: String?, isUnreadable: Bool) -> String? {
        guard !labels.isEmpty else { return nil }
        defer { labels = [] }
        let line = MappingWording.passesOver(labels, isUnreadable: isUnreadable)
        return [status, line].compactMap(\.self).joined(separator: " ")
    }
}
