import Foundation
import Testing

@testable import TelemetryKit

/// The headings of the user guide the app's help buttons open (#839): each is in the guide, has the
/// mark that gives it a page of its own in the help book, and the button asks Help Viewer for that
/// page rather than for the chapter.
@Suite("Guide topics")
struct GuideTopicTests {
    /// The guide's headings, in order: each with its anchor as GitHub makes it (a repeated heading
    /// gets -1, -2, …) and whether the line above it is the help-topic mark. Headings inside fenced
    /// code are not headings.
    static func headings() throws -> [(anchor: String, marked: Bool)] {
        let guide = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/user-guide.md")
        let lines = try String(contentsOf: guide, encoding: .utf8).components(separatedBy: .newlines)
        var result: [(anchor: String, marked: Bool)] = []
        var seen: [String: Int] = [:]
        var fenced = false
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("```") { fenced.toggle() }
            guard !fenced, line.hasPrefix("#") else { continue }
            let base = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).lowercased()
                .filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }
                .replacingOccurrences(of: " ", with: "-")
            let count = seen[base, default: 0]
            seen[base] = count + 1
            let anchor = count == 0 ? base : "\(base)-\(count)"
            let marked = index > 0 && lines[index - 1].trimmingCharacters(in: .whitespaces) == "<!-- help-topic -->"
            result.append((anchor, marked))
        }
        return result
    }

    @Test("every topic a help button opens is a heading in the guide, marked as a help topic")
    func marked() throws {
        let headings = try Self.headings()
        #expect(headings.count > 50, "the guide was not read")
        for topic in GuideTopic.allCases {
            let found = headings.filter { $0.anchor == topic.anchor }
            #expect(found.count == 1, "\(topic.anchor): \(found.count) headings with that anchor")
            #expect(
                found.first?.marked == true,
                "\(topic.anchor): put <!-- help-topic --> on the line above the heading, so it has a page of its own")
        }
    }

    @Test("Help Viewer is asked for the topic's own page; the web for the heading")
    func anchors() {
        #expect(GuideTopic.lapTerms.anchor == "best-lap-optimal-lap-and-fastest-rolling-lap")
        #expect(GuideTopic.lapTerms.helpBookAnchor == "topic-best-lap-optimal-lap-and-fastest-rolling-lap")
        #expect(GuideTopic.gyroflow.helpBookAnchor == "topic-with-gyroflow")
        #expect(GuideTopic.attributes.helpBookAnchor == "topic-attributes-what-your-channels-mean")
        #expect(GuideTopic.channelsWithNoNames.helpBookAnchor == "topic-channels-with-no-names")
        for topic in GuideTopic.allCases {
            #expect(topic.helpBookAnchor == "topic-" + topic.anchor)
        }
    }
}
