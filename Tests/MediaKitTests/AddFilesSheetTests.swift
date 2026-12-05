import Foundation
import Importers
import ProjectModel
import Testing

@testable import MediaKit

/// #757: a recording whose clock was wrong, put on a day anyway, goes with the session it filmed;
/// a reading can be stopped; and a damaged file is told in plain words.
@Suite("The Add Files sheet, from reading to report (#757)", .serialized)
struct AddFilesSheetTests {
    static let fixtures = TrackDayImportTests.fixtures

    /// Nov 14, 2023, noon UTC: the day the recordings are put on.
    static let noon = Date(timeIntervalSince1970: 1_699_963_200)

    func temporaryLogbook() -> Logbook {
        Logbook(directory: FileManager.default.temporaryDirectory.appending(path: "addfiles-\(UUID().uuidString)"))
    }

    /// A day with a logger's session at each of `hours` after noon, twenty minutes long.
    func day(withSessionsAt hours: [Double], in logbook: Logbook) throws -> (TrackDay, [LogbookEntry]) {
        let day = TrackDay(date: TrackDay.startOfDay(Self.noon), trackName: "Invented Raceway")
        try logbook.saveDay(day)
        let sessions = try hours.enumerated().map { index, hour in
            var entry = LogbookEntry(
                file: .init(path: "/day/log\(index).csv", contentHash: "log\(index)", byteCount: 1, importerID: "x"),
                car: "")
            entry.date = Self.noon.addingTimeInterval(hour * 3600)
            entry.durationSeconds = 1200
            entry.trackDayID = day.id
            try logbook.save(entry)
            return entry
        }
        return (day, sessions)
    }

    /// A camera recording with GPS, its clock at `recordedAt`, read for no day and waiting to be put
    /// on one. `file` is what is read again when it becomes a session of its own.
    func stray(recordedAt: Date, file: URL = URL(fileURLWithPath: "/day/GX010042.MP4")) -> TrackDayImport.Stray {
        let clip = ClipRecord(
            path: file.path, byteCount: 1, fingerprint: UUID().uuidString, durationSeconds: 900,
            recordedAt: recordedAt, clock: "GoPro GPS clock", hasGPS: true)
        return TrackDayImport.Stray(url: file, date: recordedAt, kind: .clip(clip))
    }

    func clip(of report: TrackDayImport.Report?) -> (ClipRecord, LogbookEntry?)? {
        guard case .clip(let clip, let session)? = report?.outcome else { return nil }
        return (clip, session)
    }

    // MARK: - A recording whose clock was wrong (R38-07)

    @Test func aWrongClockRecordingGoesWithTheOneSessionWithoutAClip() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, sessions) = try day(withSessionsAt: [0, 1, 2], in: logbook)
        // The first and the last have their video already.
        var filmed = try #require(logbook.day(id: day.id))
        filmed.clips = [sessions[0], sessions[2]].map { session in
            ClipRecord(
                path: "/day/\(session.id).MP4", byteCount: 1, fingerprint: session.id.uuidString,
                sessionID: session.id, matchedBy: .clock)
        }
        try logbook.saveDay(filmed)
        // Three days out, at a time no session of the day ran.
        let wrong = Self.noon.addingTimeInterval(-3 * 86_400 + 5 * 3600)
        let reports = TrackDayImport.place([stray(recordedAt: wrong)], onto: day, into: logbook)
        let (clip, session) = try #require(clip(of: reports.first), "\(reports.map(\.line))")
        #expect(clip.sessionID == sessions[1].id && session?.id == sessions[1].id)
        #expect(clip.matchedBy == .onlySessionWithoutClip)
        #expect(clip.isMatchedWithoutClock)
        #expect(reports.first?.madeSession == false && reports.first?.addedEntry == nil)
        #expect(logbook.entries().count == 3, "not read as a session of its own")
        let line = try #require(reports.first?.line)
        #expect(
            line.contains(
                ": its clock said another day, so it goes with the one session of this day that had no video: "))
        #expect(!line.contains("camera's clock"))
        #expect(clip.recordedAt == wrong, "the camera's clock is kept as it said")
    }

    @Test func withMoreThanOneSessionWithoutAClipItIsLeftToAssign() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, _) = try day(withSessionsAt: [0, 1], in: logbook)
        let reports = TrackDayImport.place(
            [stray(recordedAt: Self.noon.addingTimeInterval(-86_400))], onto: day, into: logbook)
        let (clip, session) = try #require(clip(of: reports.first), "\(reports.map(\.line))")
        #expect(clip.sessionID == nil && session == nil && clip.matchedBy == nil)
        #expect(logbook.day(id: day.id)?.clips.map(\.id) == [clip.id], "kept on the day")
        #expect(logbook.entries().count == 2 && reports.first?.madeSession == false, "no session of its own")
        #expect(
            reports.first?.line.hasSuffix(
                ": its clock said another day, and 2 sessions of this day have no video; assign it under Clips on "
                    + "the day") == true, "\(reports.map(\.line))")
    }

    @Test func aDayWithNoLoggerSessionStillGetsItsSessionFromTheRecording() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, _) = try day(withSessionsAt: [], in: logbook)
        // What is read again for the recording's own session: a track with positions and times,
        // standing in for the GPS in a camera's video, which no fixture has.
        // The fixture runs five and a half seconds: a session of its own at any shortest length under that.
        let gps = Self.fixtures.appending(path: "track.gpx")
        let reports = TrackDayImport.place(
            [stray(recordedAt: Self.noon.addingTimeInterval(-86_400), file: gps)], onto: day, into: logbook,
            shortestSession: 5)
        let report = try #require(reports.first)
        #expect(report.madeSession, "\(report.line)")
        let (clip, session) = try #require(clip(of: report))
        #expect(session != nil && clip.sessionID == session?.id && clip.matchedBy == .clock)
        #expect(logbook.sessions(of: day).count == 1)
    }

    /// A folder of another day put on a chosen day: its sessions keep their own dates, and each
    /// recording still goes with its own session by the clock — the clock is tried first.
    @Test func aFolderOfAnotherDayPutOnTheDayKeepsEachRecordingWithItsSession() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, sessions) = try folderOfAnotherDay(in: logbook)
        let strays = sessions.compactMap(\.date).map { stray(recordedAt: $0.addingTimeInterval(1)) }
        let reports = TrackDayImport.place(strays, onto: day, into: logbook)
        let clips = reports.compactMap { clip(of: $0)?.0 }
        #expect(clips.map(\.sessionID) == sessions.map(\.id), "\(reports.map(\.line))")
        #expect(clips.allSatisfy { $0.matchedBy == .clock })
        #expect(logbook.entries().count == 2)
    }

    /// The same folder with a third recording whose clock overlaps neither session: the two go by
    /// the clock, and the third, its clock wrong, finds no session without video and is kept to assign.
    @Test func aRecordingThatMatchesNoSessionOfTheFolderFollowsTheWrongClockRule() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, sessions) = try folderOfAnotherDay(in: logbook)
        let first = try #require(sessions.first?.date)
        var strays = sessions.compactMap(\.date).map { stray(recordedAt: $0.addingTimeInterval(1)) }
        strays.append(stray(recordedAt: first.addingTimeInterval(5 * 3600)))
        let reports = TrackDayImport.place(strays, onto: day, into: logbook)
        let clips = reports.compactMap { clip(of: $0)?.0 }
        #expect(clips.count == 3, "\(reports.map(\.line))")
        #expect(Array(clips.prefix(2)).map(\.sessionID) == sessions.map(\.id))
        #expect(clips.prefix(2).allSatisfy { $0.matchedBy == .clock })
        #expect(clips.last?.sessionID == nil && clips.last?.matchedBy == nil)
        #expect(
            reports.last?.line.hasSuffix(
                ": its clock said another day, and every session of this day has its video already; assign it "
                    + "under Clips on the day") == true, "\(reports.map(\.line))")
        #expect(logbook.entries().count == 2, "not read as a session of its own")
    }

    /// A day's only session, undated, with its clip already: the "only session there is" fallback
    /// does not hand it a wrong-clock recording.
    @Test func theDaysOnlySessionWithItsClipIsNotGivenAWrongClockRecording() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let day = TrackDay(date: TrackDay.startOfDay(Self.noon), trackName: "Invented Raceway")
        var undated = LogbookEntry(
            file: .init(path: "/day/undated.csv", contentHash: "undated", byteCount: 1, importerID: "x"), car: "")
        undated.trackDayID = day.id
        try logbook.save(undated)
        var filmed = day
        filmed.clips = [
            ClipRecord(
                path: "/day/GX010001.MP4", byteCount: 1, fingerprint: "own", sessionID: undated.id,
                matchedBy: .onlySessionThatDay)
        ]
        try logbook.saveDay(filmed)
        let reports = TrackDayImport.place(
            [stray(recordedAt: Self.noon.addingTimeInterval(-86_400))], onto: day, into: logbook)
        let (clip, session) = try #require(clip(of: reports.first), "\(reports.map(\.line))")
        #expect(clip.sessionID == nil && session == nil && clip.matchedBy == nil)
        #expect(
            reports.first?.line.hasSuffix(
                "every session of this day has its video already; assign it under Clips on the day") == true,
            "\(reports.map(\.line))")
    }

    /// A chosen day with two logger sessions of a folder dated three days before it, keeping their
    /// own dates (a session put on a chosen day keeps its date, #456).
    func folderOfAnotherDay(in logbook: Logbook) throws -> (TrackDay, [LogbookEntry]) {
        let day = TrackDay(date: TrackDay.startOfDay(Self.noon), trackName: "Invented Raceway")
        try logbook.saveDay(day)
        let earlier = Self.noon.addingTimeInterval(-3 * 86_400)
        let sessions = try [0.0, 1.0].enumerated().map { index, hour in
            var entry = LogbookEntry(
                file: .init(path: "/old/log\(index).csv", contentHash: "old\(index)", byteCount: 1, importerID: "x"),
                car: "")
            entry.date = earlier.addingTimeInterval(hour * 3600)
            entry.durationSeconds = 1200
            entry.trackDayID = day.id
            try logbook.save(entry)
            return entry
        }
        return (day, sessions)
    }

    @Test func aRecordingWhoseClockAgreesIsMatchedByItAsBefore() throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let (day, sessions) = try day(withSessionsAt: [0, 1], in: logbook)
        // Five minutes into the second session.
        let reports = TrackDayImport.place(
            [stray(recordedAt: Self.noon.addingTimeInterval(3600 + 300))], onto: day, into: logbook)
        let (clip, _) = try #require(clip(of: reports.first), "\(reports.map(\.line))")
        #expect(clip.sessionID == sessions[1].id && clip.matchedBy == .clock)
        #expect(!clip.isMatchedWithoutClock)
        #expect(reports.first?.line.contains(": goes with the session ") == true, "\(reports.map(\.line))")
    }

    /// With no day chosen, a recording no session's time takes in is kept on the day for the user.
    @Test func aClipNoSessionTakesInIsLeftToAssign() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        // A session on the clip's own day, at midnight for a minute: long before the clip.
        let clip = try await ClipMatcher.record(Self.fixtures.appending(path: "test-3s.mp4"), chapters: [])
        let recorded = try #require(clip.recordedAt)
        var early = LogbookEntry(
            file: .init(path: "/s/early.csv", contentHash: "early", byteCount: 1, importerID: "x"), car: "")
        early.date = TrackDay.startOfDay(recorded)
        early.durationSeconds = 60
        _ = try logbook.assignDay(to: &early)
        try logbook.save(early)
        let reports = await TrackDayImport.run([Self.fixtures.appending(path: "test-3s.mp4")], into: logbook)
        let line = try #require(reports.first).line
        #expect(line.hasSuffix("no session at that time; assign it under Clips on the day"), "\(line)")
    }

    // MARK: - Stop (R38-20)

    static let three = ["racechrono-v3.csv", "racerender-basic.csv", "session.vbo"].map { fixtures.appending(path: $0) }

    /// Cancels the task the import runs in as the first file is begun: that file is read, and no
    /// other.
    static let stopAtTheFirst: @Sendable (Int, Int, URL) -> Void = { index, _, _ in
        if index == 0 { withUnsafeCurrentTask { $0?.cancel() } }
    }

    @Test func aStoppedReadingKeepsTheFileInHandAndReadsNoMore() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let reports = await Task {
            await TrackDayImport.run(Self.three, into: logbook, progress: Self.stopAtTheFirst)
        }.value
        #expect(reports.map(\.url.lastPathComponent) == ["racechrono-v3.csv"], "\(reports.map(\.line))")
        #expect(reports.first?.isAdded == true)
        #expect(logbook.entries().count == 1, "only what was read")
        #expect(TrackDayImport.fileCount(of: Self.three) == 3)
        #expect(
            TrackDayImport.summary(of: reports, chosenDay: nil, stopped: (reports.count, 3))
                .hasPrefix("Stopped after 1 of 3 files. 1 session added"))
    }

    @Test func aStoppedReadingWithFilesKeptBackStopsToo() async throws {
        let logbook = temporaryLogbook()
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        // With no day chosen and files kept back: the reading that asks about a file dated apart.
        let reports = await Task {
            await TrackDayImport.run(Self.three, into: logbook, strays: .kept, progress: Self.stopAtTheFirst)
        }.value
        #expect(reports.map(\.url.lastPathComponent) == ["racechrono-v3.csv"], "\(reports.map(\.line))")
        #expect(logbook.entries().count <= 1)
    }

    // MARK: - A damaged file (R38-11)

    @Test func aVideoThatWillNotOpenIsToldPlainly() {
        for error: any Error in [
            MediaProbeError.unreadable(URL(fileURLWithPath: "/v/a.MP4")),
            MediaProbeError.noVideoTrack(URL(fileURLWithPath: "/v/a.MP4")),
        ] {
            let text = error.localizedDescription
            #expect(!text.contains("error 0") && !text.contains("MediaProbeError") && !text.contains("/v/"), "\(text)")
        }
    }

    @Test func aDamagedLoggerFileIsToldPlainlyInItsLine() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "damaged-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A RaceChrono export cut off after its header: no data rows.
        let whole = try String(contentsOf: Self.fixtures.appending(path: "racechrono-v3.csv"), encoding: .utf8)
        let lines = whole.split(separator: "\n", omittingEmptySubsequences: false)
        let header = try #require(lines.firstIndex { $0.hasPrefix("timestamp") })
        let cut = folder.appending(path: "session_cut.csv")
        try lines[...(header + 2)].joined(separator: "\n").write(to: cut, atomically: true, encoding: .utf8)
        let logbook = Logbook(directory: folder.appending(path: "logbook"))
        let reports = await TrackDayImport.run([cut], into: logbook)
        let line = try #require(reports.first).line
        #expect(line.hasPrefix("session_cut.csv — could not be read: "), "\(line)")
        #expect(
            !line.contains("ImportError") && !line.contains("error 0") && !line.contains("operation couldn"), "\(line)")
        #expect(
            line.contains("export it again") || line.contains("Nothing was recorded")
                || line.contains("nothing was recorded"), "\(line)")
    }
}
