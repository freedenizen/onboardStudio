import Foundation
import Testing

@testable import ProjectModel

// A day and its clips, and sessions that move or go.
extension LogbookUndoSinceTests {
    private static func day(_ name: String, clips: [ClipRecord] = []) -> TrackDay {
        TrackDay(date: Date(timeIntervalSince1970: 0), trackName: name, car: "Red", clips: clips)
    }

    private static func entry(_ hash: String, on day: TrackDay) -> LogbookEntry {
        LogbookEntry(
            file: .init(path: "/d/\(hash).csv", contentHash: hash, byteCount: 1, importerID: "x"),
            trackName: day.trackName, car: "Red", trackDayID: day.id)
    }

    /// A clip that a video gave the day, or that was read again, is not the edit's.
    @Test func aDaysEditTakenBackLeavesTheClipEnteredSinceAndTheTimeReadAgain() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let day = Self.day("Stadium", clips: [ClipRecord(path: "/c/a.mp4", byteCount: 1, fingerprint: "a")])
        try logbook.saveDay(day)
        let before = logbook.snapshot()
        var edited = try #require(logbook.day(id: day.id))
        (edited.notes, edited.conditions.tyres) = ("Windy", "Slicks")
        try logbook.saveDay(edited)
        let change = LogbookChange(from: before, to: logbook.snapshot())

        edited.clips[0].durationSeconds = 90
        edited.clips.append(ClipRecord(path: "/c/b.mp4", byteCount: 1, fingerprint: "b"))
        edited.conditions.sheet.wing = "3"
        try logbook.saveDay(edited)
        try logbook.apply(change.reversed)
        let undone = try #require(logbook.day(id: day.id))
        #expect(undone.notes.isEmpty && undone.conditions.tyres.isEmpty && undone.conditions.sheet.wing == "3")
        #expect(undone.clips == edited.clips, "Undo of the day's notes took the clip off the day")
        try logbook.apply(change)
        let redone = try #require(logbook.day(id: day.id))
        #expect(redone.notes == "Windy" && redone.clips == edited.clips)
    }

    @Test func aClipGivenToAnotherSessionGoesBackWithWhereItLayThere() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var day = Self.day("Stadium")
        let (first, second) = (Self.entry("a", on: day), Self.entry("b", on: day))
        day.clips = [
            ClipRecord(path: "/c/a.mp4", byteCount: 1, fingerprint: "a", sessionID: first.id, matchedBy: .clock)
        ]
        try logbook.saveDay(day)
        let before = logbook.snapshot()
        (day.clips[0].sessionID, day.clips[0].matchedBy) = (second.id, .byHand)
        try logbook.saveDay(day)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        // Lined up since with the session it was given to, which says nothing of the first.
        day.clips[0].lineUp = .init(sessionID: second.id, sessionTime: 4, origin: .byHand)
        day.clips[0].path = "/moved/a.mp4"
        try logbook.saveDay(day)
        try logbook.apply(change.reversed)
        let clip = try #require(logbook.day(id: day.id)?.clips.first)
        #expect(clip.sessionID == first.id && clip.matchedBy == .clock && clip.lineUp == nil)
        #expect(clip.path == "/moved/a.mp4")
    }

    @Test func aSessionMovedGoesBackWithItsClipAndWhatWasWrittenOnBothSince() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        var (from, to) = (Self.day("Stadium"), Self.day("Hilltop"))
        to.car = "Blue"
        let entry = Self.entry("a", on: from)
        from.clips = [ClipRecord(path: "/c/a.mp4", byteCount: 1, fingerprint: "a", sessionID: entry.id)]
        try logbook.saveDay(from)
        try logbook.saveDay(to)
        try logbook.save(entry)
        let before = logbook.snapshot()
        try logbook.move([entry.id], toDay: to.id)
        let change = LogbookChange(from: before, to: logbook.snapshot())

        var written = try #require(logbook.entry(id: entry.id))
        #expect(written.trackDayID == to.id && written.car == "Blue")
        written.projects = [.init(path: "/v/a.onboardproj", name: "a")]
        try logbook.save(written)
        var day = try #require(logbook.day(id: to.id))
        day.clips[0].lineUp = .init(sessionID: entry.id, sessionTime: 4, origin: .byHand)
        day.clips.append(ClipRecord(path: "/c/b.mp4", byteCount: 1, fingerprint: "b"))
        try logbook.saveDay(day)

        try logbook.apply(change.reversed)
        let undone = try #require(logbook.entry(id: entry.id))
        #expect(undone.trackDayID == from.id && undone.car == "Red" && undone.trackName == "Stadium")
        #expect(undone.projects.count == 1)
        #expect(logbook.day(id: from.id)?.clips == [day.clips[0]], "its clip, as it was lined up since")
        #expect(logbook.day(id: to.id)?.clips == [day.clips[1]])

        try logbook.apply(change)
        #expect(logbook.entry(id: entry.id)?.trackDayID == to.id)
        #expect(logbook.day(id: from.id)?.clips.isEmpty == true)
        #expect(logbook.day(id: to.id)?.clips.map(\.path).sorted() == ["/c/a.mp4", "/c/b.mp4"])
        #expect(logbook.day(id: to.id)?.clips.first { $0.path == "/c/a.mp4" }?.lineUp != nil)
    }

    /// A video entered another clip for the session on the day it was moved to: no edit of the Logbook's.
    @Test(arguments: [false, true]) func aClipGivenToAMovedSessionSinceGoesBackWithIt(toADayMade: Bool) throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (from, to) = (Self.day("Stadium"), Self.day("Hilltop"))
        let entry = Self.entry("a", on: from)
        try logbook.saveDay(from)
        try logbook.save(entry)
        if !toADayMade { try logbook.saveDay(to) }
        let before = logbook.snapshot()
        if toADayMade { try logbook.saveDay(to) }
        try logbook.move([entry.id], toDay: to.id)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        var day = try #require(logbook.day(id: to.id))
        let clip = ClipRecord(path: "/c/new.mp4", byteCount: 1, fingerprint: "n", sessionID: entry.id)
        day.clips.append(clip)
        try logbook.saveDay(day)

        try logbook.apply(change.reversed)
        #expect(logbook.entry(id: entry.id)?.trackDayID == from.id)
        #expect(logbook.day(id: from.id)?.clips == [clip])
        #expect(logbook.day(id: to.id)?.clips == (toADayMade ? nil : []))
        try logbook.apply(change)
        #expect(logbook.entry(id: entry.id)?.trackDayID == to.id)
        #expect(logbook.day(id: from.id)?.clips.isEmpty == true && logbook.day(id: to.id)?.clips == [clip])
    }

    @Test func aSessionAddedIsTakenOutWholeAndAddedAgainAsItWas() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let day = Self.day("Stadium")
        try logbook.saveDay(day)
        let before = logbook.snapshot()
        let entry = Self.entry("a", on: day)
        try logbook.save(entry)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        let added = try #require(logbook.entry(id: entry.id))
        var written = added
        written.notes = "Windy"
        try logbook.save(written)
        try logbook.apply(change.reversed)
        #expect(logbook.entries().isEmpty && logbook.days().count == 1)
        try logbook.apply(change)
        #expect(logbook.entry(id: entry.id) == added)
    }

    @Test func anEditOfSeveralSessionsLeavesWhatWasWrittenOnSomeOfThem() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let day = Self.day("Stadium")
        let entries = ["a", "b", "c"].map { Self.entry($0, on: day) }
        for entry in entries { try logbook.save(entry) }
        let before = logbook.snapshot()
        for var entry in entries {
            entry.car = "Blue"
            try logbook.save(entry)
        }
        let change = LogbookChange(from: before, to: logbook.snapshot())
        var written = try #require(logbook.entry(id: entries[1].id))
        written.exports = [.init(path: "/v/a.mp4", name: "a.mp4")]
        try logbook.save(written)
        try logbook.apply(change.reversed)
        for entry in entries {
            let undone = try #require(logbook.entry(id: entry.id))
            #expect(undone.car == "Red" && undone.exports.count == (entry.id == written.id ? 1 : 0))
            #expect(undone == before.entries.first { $0.id == entry.id } || entry.id == written.id)
        }
    }

    /// A session taken out is a whole one: it comes back as it was, and goes again with whatever was written on it.
    @Test func aSessionTakenOutComesBackWholeAndGoesAgainWhole() throws {
        let logbook = Self.logbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let day = Self.day("Stadium")
        let entry = Self.entry("a", on: day)
        try logbook.saveDay(day)
        try logbook.save(entry)
        let before = logbook.snapshot()
        try logbook.removeDay(id: day.id, andSessions: true)
        let change = LogbookChange(from: before, to: logbook.snapshot())
        try logbook.apply(change.reversed)
        #expect(LogbookChange(from: before, to: logbook.snapshot()).isEmpty)

        var written = try #require(logbook.entry(id: entry.id))
        written.notes = "Windy"
        try logbook.save(written)
        try logbook.apply(change)
        #expect(logbook.entries().isEmpty && logbook.days().isEmpty)
    }
}
