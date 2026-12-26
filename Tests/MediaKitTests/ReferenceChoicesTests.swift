import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// The Logbook's rows of the Coaching window's *Compared with* menu: the reference in force is always one (#934).
@Suite("What Coaching can be compared with, from the Logbook (#934)")
struct ReferenceChoicesTests {
    typealias Reference = CoachingSettings.Reference

    static let line = LapLineSpec(latitude: 50, longitude: 6)

    static func entry(_ day: Int, best: Double, lap: Int, timing: SessionTiming? = .file()) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/none/\(day).csv", contentHash: "\(day)", byteCount: 1, importerID: "test"),
            trackName: "Stadium",
            date: Date(timeIntervalSince1970: Double(day) * 86_400), car: "Miata")
        entry.bestLap = best
        entry.bestLapNumber = lap
        entry.lapTiming = timing
        return entry
    }

    /// The best, the last visit, and one that is neither, timed by a line.
    let best = Self.entry(100, best: 58, lap: 3)
    let last = Self.entry(300, best: 61, lap: 2, timing: .circuit(Self.line))
    let neither = Self.entry(200, best: 60, lap: 5, timing: .own(Self.line))
    let own = Self.entry(400, best: 59, lap: 1)
    var candidates: [LogbookEntry] { [last, neither, best] }

    func choices(_ stored: Reference, inVideo: Bool) -> [LogbookReferences.Choice] {
        LogbookReferences.choices(
            among: candidates, for: own, stored: stored, entries: candidates + [own], inVideo: inVideo)
    }

    @Test(arguments: [false, true]) func whateverIsStoredHasOneRow(inVideo: Bool) {
        let gone = UUID()
        for id in [best.id, last.id, neither.id, own.id, gone] {
            for lap in [nil, 2, 3, 4, 5, 7] as [Int?] {
                let stored = Reference.logbook(entryID: id, lap: lap)
                let rows = choices(stored, inVideo: inVideo)
                #expect(rows.count { $0.reference == stored } == 1, "\(stored)")
                #expect(Set(rows.map(\.reference)).count == rows.count, "each row is another choice")
            }
        }
    }

    /// B was coached against lap 7 of A, and A was timed another way: it is A's best now.
    @Test func aSessionsBestIsSaidToBe() throws {
        let stored = Reference.logbook(entryID: neither.id, lap: nil)
        let rows = choices(stored, inVideo: false)
        let index = try #require(rows.firstIndex { $0.reference == stored })
        #expect(rows[index].title.hasPrefix("Stadium, ") && rows[index].title.hasSuffix(", best lap · Miata"))
        #expect(rows[index - 1].reference == .logbook(entryID: neither.id, lap: 5), "beside the one by its number")
    }

    /// A video saved with a lap by its number, of a session timed by a line.
    @Test func aLapByItsNumberInAVideoIsSaidToBe() throws {
        let stored = Reference.logbook(entryID: neither.id, lap: 4)
        let row = try #require(choices(stored, inVideo: true).first { $0.reference == stored })
        #expect(row.title.hasSuffix(", lap 4 · Miata"))
    }

    /// Nothing is added where a row is there already, and a video is not told the Logbook's number.
    @Test func theRowsAreAsTheyWereOtherwise() {
        let rows = choices(.sessionBest, inVideo: false)
        #expect(
            rows.map(\.reference) == [
                .logbook(entryID: best.id, lap: nil), .logbook(entryID: last.id, lap: nil),
                .logbook(entryID: last.id, lap: 2), .logbook(entryID: neither.id, lap: 5),
                .logbook(entryID: best.id, lap: 3),
            ])
        #expect(rows[0].title.hasPrefix("Personal best here — Stadium") && rows[0].title.hasSuffix(", lap 3"))
        #expect(rows[1].title.hasPrefix("Last visit — Stadium"))
        #expect(choices(.logbook(entryID: best.id, lap: nil), inVideo: false) == rows)
        let video = choices(.sessionBest, inVideo: true)
        #expect(
            video.map(\.reference) == [
                .logbook(entryID: best.id, lap: nil), .logbook(entryID: last.id, lap: nil),
                .logbook(entryID: neither.id, lap: nil), .logbook(entryID: best.id, lap: 3),
            ])
        #expect(video[1].title.hasSuffix(", best lap") && video[2].title.hasSuffix(", best lap · Miata"))
    }

    /// None at the circuit, and the one chosen filed elsewhere since, or not there any more.
    @Test func oneNoLongerAtTheCircuitIsStillNamed() {
        let stored = Reference.logbook(entryID: best.id, lap: 3)
        let filed = LogbookReferences.choices(among: [], for: own, stored: stored, entries: [best], inVideo: false)
        #expect(filed.map(\.reference) == [stored] && filed[0].title.hasSuffix(", lap 3 · Miata"))
        let gone = LogbookReferences.choices(among: [], for: own, stored: stored, entries: [], inVideo: false)
        #expect(gone == [.init(reference: stored, title: "A session no longer in the Logbook")])
        // Not read yet, as in a video opened on its own: it may well be there.
        let unread = LogbookReferences.choices(among: [], for: nil, stored: stored, entries: nil, inVideo: true)
        #expect(unread == [.init(reference: stored, title: "A session in the Logbook")])
        #expect(
            LogbookReferences.choices(among: [], for: own, stored: .sessionBest, entries: [], inVideo: true).isEmpty)
    }
}
