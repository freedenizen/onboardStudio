import Foundation
import Importers
import ProjectModel
import TelemetryKit
import Testing

@testable import MediaKit

/// #752: with a day chosen, Put on Their Own Days filed each file on the day its own date said,
/// so a recording from a camera whose clock was wrong became a track day of its own — the
/// question about a file dated away from the rest (#655) was asked only with no day chosen. Now
/// the files are filed as a batch with no day chosen is, and that one file waits to be asked about.
@Suite("Files put on their own days, one dated apart (#752)", .serialized)
struct TrackDayStraysOwnDaysTests {
    /// Three fixtures dated one day at one circuit, and one dated another day.
    static let sameDay = TrackDayLoneDatesTests.sameDay
    static let another = TrackDayLoneDatesTests.another

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "own-days-\(UUID().uuidString)"))
    }

    func fixtures(_ names: [String]) -> [URL] { names.map { TrackDayImportTests.fixtures.appending(path: $0) } }

    /// A day long before any fixture was written, whose circuit was typed.
    func aDayInThePast(in logbook: Logbook) throws -> TrackDay {
        let day = TrackDay(date: Date(timeIntervalSince1970: 1_700_000_000), trackName: "Chosen", car: "GR86")
        try logbook.saveDay(day)
        return day
    }

    func waiting(in reports: [TrackDayImport.Report]) -> [TrackDayImport.Stray] {
        reports.compactMap { if case .waiting(let stray) = $0.outcome { stray } else { nil } }
    }

    func added(in reports: [TrackDayImport.Report]) -> [LogbookEntry] {
        reports.compactMap { if case .added(let entry) = $0.outcome { entry } else { nil } }
    }

    /// Another day's folder added to the chosen day, every file kept back, then put on their own
    /// days: the three of one date are filed, the fourth waits.
    func putOnTheirOwnDays(in logbook: Logbook) async throws -> (chosen: TrackDay, placed: [TrackDayImport.Report]) {
        let chosen = try aDayInThePast(in: logbook)
        let reports = await TrackDayImport.run(
            fixtures(Self.sameDay + [Self.another]), into: logbook, day: chosen, strays: .kept)
        let strays = waiting(in: reports)
        #expect(strays.count == 4, "\(reports.map(\.line))")
        #expect(strays.allSatisfy { $0.rest == nil })
        return (chosen, TrackDayImport.place(strays, onto: nil, into: logbook))
    }

    @Test("The file dated apart from the others is asked about again, against their day")
    func theOddFileWaitsAgain() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (chosen, placed) = try await putOnTheirOwnDays(in: logbook)
        #expect(placed.count == 4)
        let sessions = added(in: placed)
        #expect(sessions.count == 3, "\(placed.map(\.line))")
        let ids = Set(sessions.compactMap(\.trackDayID))
        #expect(ids.count == 1 && !ids.contains(chosen.id))
        let rest = try #require(ids.first.flatMap { logbook.day(id: $0) })

        let odd = try #require(waiting(in: placed).first, "\(placed.map(\.line))")
        #expect(waiting(in: placed).count == 1)
        #expect(odd.url.lastPathComponent == Self.another)
        #expect(odd.rest?.id == rest.id)
        #expect(odd.reason.hasSuffix(", not the date of the other files"), "\(odd.reason)")
        // Nothing of it is in the logbook yet: no session, and no day of its date.
        #expect(logbook.entries().count == 3)
        #expect(Set(logbook.days().map(\.id)) == [chosen.id, rest.id])
        #expect(logbook.sessions(of: chosen).isEmpty)
    }

    @Test("Asked again, it goes on the others' day, or on its own and is not asked a third time")
    func theSecondAnswer() async throws {
        for ontoTheRest in [true, false] {
            let logbook = temporaryLogbook()
            defer { try? FileManager.default.removeItem(at: logbook.directory) }
            let (chosen, placed) = try await putOnTheirOwnDays(in: logbook)
            let odd = try #require(waiting(in: placed).first)
            let rest = try #require(odd.rest)
            let second = TrackDayImport.place([odd], onto: ontoTheRest ? rest : nil, into: logbook)
            #expect(waiting(in: second).isEmpty, "\(second.map(\.line))")
            let entry = try #require(added(in: second).first, "\(second.map(\.line))")
            if ontoTheRest {
                #expect(entry.trackDayID == rest.id)
                #expect(logbook.days().count == 2)
                #expect(logbook.sessions(of: rest).count == 4)
            } else {
                #expect(entry.trackDayID != rest.id && entry.trackDayID != chosen.id)
                #expect(logbook.days().count == 3)
                #expect(second.first?.dayLabel != nil)
            }
        }
    }

    /// The case #752 reported: the file dated apart is a camera recording whose clock was wrong.
    @Test("A recording dated apart is asked about, and goes on the others' day or its own")
    func aRecordingDatedApart() async throws {
        for ontoTheRest in [true, false] {
            let logbook = temporaryLogbook()
            defer { try? FileManager.default.removeItem(at: logbook.directory) }
            let chosen = try aDayInThePast(in: logbook)
            let reports = await TrackDayImport.run(fixtures(Self.sameDay), into: logbook, day: chosen, strays: .kept)
            let sessions = waiting(in: reports)
            #expect(sessions.count == 3, "\(reports.map(\.line))")
            // A recording with no GPS, its clock on a day neither the logs' nor the chosen one's.
            let record = ClipRecord(
                path: "/cards/GX010009.MP4", byteCount: 1, fingerprint: "invented-wrong-clock", durationSeconds: 60,
                recordedAt: Date(timeIntervalSince1970: 1_600_000_000))
            let clip = TrackDayImport.Stray(
                url: URL(fileURLWithPath: record.path), date: record.recordedAt, kind: .clip(record))
            #expect(clip.rest == nil)

            let placed = TrackDayImport.place(sessions + [clip], onto: nil, into: logbook)
            let entries = added(in: placed)
            #expect(entries.count == 3, "\(placed.map(\.line))")
            let ids = Set(entries.compactMap(\.trackDayID))
            #expect(ids.count == 1 && !ids.contains(chosen.id))
            let rest = try #require(ids.first.flatMap { logbook.day(id: $0) })
            let odd = try #require(waiting(in: placed).first, "\(placed.map(\.line))")
            #expect(waiting(in: placed).count == 1)
            #expect(odd.isClip && odd.rest?.id == rest.id)
            // No day for the recording yet, and it is on none.
            #expect(Set(logbook.days().map(\.id)) == [chosen.id, rest.id])
            #expect(logbook.days().allSatisfy { $0.clips.isEmpty })

            let second = TrackDayImport.place([odd], onto: ontoTheRest ? rest : nil, into: logbook)
            #expect(waiting(in: second).isEmpty, "\(second.map(\.line))")
            #expect(second.first?.isClip == true, "\(second.map(\.line))")
            if ontoTheRest {
                #expect(logbook.day(id: rest.id)?.clips.map(\.fingerprint) == ["invented-wrong-clock"])
                #expect(Set(logbook.days().map(\.id)) == [chosen.id, rest.id])
            } else {
                // Asked once, then put on a day of its own date.
                let own = try #require(logbook.days().first { $0.id != chosen.id && $0.id != rest.id })
                #expect(own.date == TrackDay.startOfDay(Date(timeIntervalSince1970: 1_600_000_000)))
                #expect(own.clips.map(\.fingerprint) == ["invented-wrong-clock"])
                #expect(logbook.days().count == 3)
                #expect(logbook.day(id: rest.id)?.clips.isEmpty == true)
            }
        }
    }

    @Test("Files of several days are all filed, none asked about")
    func severalDaysAreNotAskedAbout() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let chosen = try aDayInThePast(in: logbook)
        // Two days with two files each, and one file alone: no one day it could be of.
        let names = ["racechrono-v2.csv", "session.vbo", "activity.tcx", "track.gpx", Self.another]
        let reports = await TrackDayImport.run(fixtures(names), into: logbook, day: chosen, strays: .kept)
        #expect(waiting(in: reports).count == 5, "\(reports.map(\.line))")
        let placed = TrackDayImport.place(waiting(in: reports), onto: nil, into: logbook)
        #expect(waiting(in: placed).isEmpty, "\(placed.map(\.line))")
        #expect(added(in: placed).count == 5)
        #expect(Set(added(in: placed).compactMap(\.trackDayID)).count == 3)
        #expect(logbook.sessions(of: chosen).isEmpty)
    }

    @Test("One file not of the chosen day, among files that were, goes on its own day unasked")
    func aSingleStrayIsFiledUnasked() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        // The day the three fixtures say they were driven, in this machine's calendar.
        let session = try FormatDetector.importSession(at: fixtures(["racechrono-v2.csv"])[0])
        let chosen = TrackDay(date: try #require(session.info.createdAt), trackName: "Chosen")
        try logbook.saveDay(chosen)
        let reports = await TrackDayImport.run(
            fixtures(Self.sameDay + [Self.another]), into: logbook, day: chosen, strays: .kept)
        #expect(logbook.sessions(of: chosen).count == 3, "\(reports.map(\.line))")
        let strays = waiting(in: reports)
        #expect(strays.count == 1)
        let placed = TrackDayImport.place(strays, onto: nil, into: logbook)
        #expect(waiting(in: placed).isEmpty, "\(placed.map(\.line))")
        let entry = try #require(added(in: placed).first)
        #expect(entry.trackDayID != chosen.id)
        #expect(logbook.days().count == 2)
    }

    @Test("A recording among the files is the picture of its session")
    func aClipPairsWithItsSession() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let chosen = try aDayInThePast(in: logbook)
        let reports = await TrackDayImport.run(fixtures([Self.another]), into: logbook, day: chosen, strays: .kept)
        let session = try #require(waiting(in: reports).first)
        guard case .session(let reading) = session.kind, let began = reading.entry.date else {
            Issue.record("not a dated session: \(reports.map(\.line))")
            return
        }
        // A recording made while that session was driven, which the file alone would date.
        let record = ClipRecord(
            path: "/cards/GX010001.MP4", byteCount: 1, fingerprint: "invented-recording", durationSeconds: 60,
            recordedAt: began.addingTimeInterval(1))
        let clip = TrackDayImport.Stray(
            url: URL(fileURLWithPath: record.path), date: record.recordedAt, kind: .clip(record))
        // The recording first: the sessions are filed before the clips all the same.
        let placed = TrackDayImport.place([clip, session], onto: nil, into: logbook)
        #expect(waiting(in: placed).isEmpty, "\(placed.map(\.line))")
        let entry = try #require(added(in: placed).first)
        let line = try #require(placed.first { $0.isClip })
        guard case .clip(let filed, let owner) = line.outcome else { return }
        #expect(owner?.id == entry.id && filed.sessionID == entry.id, "\(line.line)")
        #expect(logbook.day(id: try #require(entry.trackDayID))?.clips.map(\.fingerprint) == ["invented-recording"])
    }

    @Test("A file of the chosen date at another circuit goes on the day its date and circuit say")
    func aStrayByItsCircuitAlone() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let circuits = Array(CircuitCatalog.all.prefix(2))
        #expect(circuits.count == 2)
        var chosen = try aDayInThePast(in: logbook)
        chosen.circuitID = circuits[0].id
        try logbook.saveDay(chosen)
        // An invented session of the chosen date, at the other circuit.
        var entry = LogbookEntry(
            file: .init(path: "/logs/invented.csv", contentHash: "invented", byteCount: 1, importerID: "x"), car: "")
        entry.date = chosen.date.addingTimeInterval(3 * 3_600)
        entry.circuitID = circuits[1].id
        let url = URL(fileURLWithPath: entry.file.path)
        let stray = try #require(
            TrackDayImport.Stray(TrackDayImport.Reading(entry: entry), at: url, against: chosen))
        #expect(stray.date == nil && stray.circuit != nil)
        let placed = TrackDayImport.place([stray], onto: nil, into: logbook)
        let filed = try #require(added(in: placed).first, "\(placed.map(\.line))")
        let own = try #require(filed.trackDayID.flatMap { logbook.day(id: $0) })
        #expect(own.id != chosen.id && own.date == chosen.date && own.circuitID == circuits[1].id)
    }
}
