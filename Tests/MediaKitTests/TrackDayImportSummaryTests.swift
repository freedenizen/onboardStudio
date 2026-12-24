import Foundation
import Importers
import ProjectModel
import Testing

@testable import MediaKit

/// What the Add Files report says in its first line and of each file (#665).
@Suite("Add Files report (#665)")
struct TrackDayImportSummaryTests {
    private func entry(_ name: String, at date: Date? = nil) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/day/\(name)", contentHash: name, byteCount: 1, importerID: "x"), car: "")
        entry.date = date
        entry.trackName = "Test Circuit"
        return entry
    }

    private func added(_ name: String) -> TrackDayImport.Report {
        TrackDayImport.Report(url: URL(fileURLWithPath: "/day/\(name)"), outcome: .added(entry(name)))
    }

    /// A recording: the picture of a logger's session, or — `madeSession` — read as its own.
    private func clip(_ name: String, madeSession: Bool = false, at date: Date? = nil) -> TrackDayImport.Report {
        let record = ClipRecord(path: "/day/\(name)", byteCount: 1, fingerprint: name)
        return TrackDayImport.Report(
            url: URL(fileURLWithPath: "/day/\(name)"), outcome: .clip(record, session: entry(name, at: date)),
            madeSession: madeSession)
    }

    @Test func theSessionsCountedAreTheOnesTheTableThenShows() {
        // Six logger files, six recordings of them, and three recordings with no logger session:
        // nine sessions in the table, where the line used to say six.
        var reports = (1...6).map { added("log\($0).csv") }
        reports += (1...6).map { clip("GX01000\($0).MP4") }
        reports += (7...9).map { clip("GX01000\($0).MP4", madeSession: true) }
        #expect(
            TrackDayImport.summary(of: reports, chosenDay: nil)
                == "9 sessions added, 3 of them from camera recordings with no logger session, 9 clips added.")
        #expect(reports.compactMap(\.addedEntry).count == 9)
    }

    @Test func recordingsAloneAreSessionsToo() {
        let one = [clip("GX010001.MP4", madeSession: true)]
        #expect(
            TrackDayImport.summary(of: one, chosenDay: nil)
                == "1 session added, from a camera recording with no logger session, 1 clip added.")
        let two = one + [clip("GX010002.MP4", madeSession: true)]
        #expect(
            TrackDayImport.summary(of: two, chosenDay: nil)
                == "2 sessions added, from camera recordings with no logger session, 2 clips added.")
    }

    /// #752: a recording read as a session of its own was never counted among the sessions that
    /// went on their own days, so the line said some had when all had.
    @Test func sessionsOnTheirOwnDaysAreCountedWithTheRecordingsReadAsSessions() {
        let chosen = UUID()
        let elsewhere = UUID()
        func onDay(_ report: TrackDayImport.Report, _ day: UUID) -> TrackDayImport.Report {
            let moved: TrackDayImport.Outcome
            switch report.outcome {
            case .added(var entry):
                entry.trackDayID = day
                moved = .added(entry)
            case .clip(let clip, var session?):
                session.trackDayID = day
                moved = .clip(clip, session: session)
            default: moved = report.outcome
            }
            return TrackDayImport.Report(url: report.url, outcome: moved, madeSession: report.madeSession)
        }
        let all = [
            onDay(added("a.csv"), elsewhere), onDay(added("b.csv"), elsewhere),
            onDay(clip("GX010001.MP4", madeSession: true), elsewhere),
        ]
        #expect(
            TrackDayImport.summary(of: all, chosenDay: chosen)
                == "3 sessions added, on their own days, 1 of them from a camera recording with no logger session, "
                + "1 clip added.")
        let one = [onDay(clip("GX010001.MP4", madeSession: true), elsewhere)]
        #expect(TrackDayImport.summary(of: one, chosenDay: chosen).hasPrefix("1 session added, on its own day, "))
        let mixed = all + [onDay(added("c.csv"), chosen), onDay(clip("GX010002.MP4", madeSession: true), chosen)]
        let said = TrackDayImport.summary(of: mixed, chosenDay: chosen)
        #expect(said.hasPrefix("5 sessions added, 3 of them on their own days, "), "\(said)")
        // With no day chosen, there is no elsewhere to speak of.
        #expect(TrackDayImport.summary(of: all, chosenDay: nil).hasPrefix("3 sessions added, 1 of them from"))
    }

    @Test func theRestOfTheLineCountsWhatWasThereApart() {
        #expect(TrackDayImport.summary(of: [], chosenDay: nil) == "Nothing in those files that this app reads.")
        // A folder chosen, and nothing in it to read, is said to be the folder's (#895).
        #expect(
            TrackDayImport.summary(of: [], chosenDay: nil, folders: 1)
                == "That folder holds no file this app reads: no logger's data and no camera video.")
        #expect(TrackDayImport.summary(of: [], chosenDay: nil, folders: 2).hasPrefix("Those folders hold no file"))
        let reports = [
            added("a.csv"), clip("a.MP4"),
            TrackDayImport.Report(url: URL(fileURLWithPath: "/day/b.csv"), outcome: .alreadyThere(entry("b.csv"))),
            TrackDayImport.Report(url: URL(fileURLWithPath: "/day/notes.csv"), outcome: .notRecognised),
        ]
        #expect(
            TrackDayImport.summary(of: reports, chosenDay: nil)
                == "1 session added, 1 clip added, 1 session already in the logbook, 1 not read.")
    }

    /// A file it does not read says which ones it does, briefly, in its one line (#820).
    @Test func aFileNotReadSaysWhichFilesAreRead() {
        let line = TrackDayImport.Report(url: URL(fileURLWithPath: "/day/notes.csv"), outcome: .notRecognised).line
        #expect(line == "notes.csv — not a data file this app reads; \(FormatDetector.formatsInBrief())")
        #expect(line.contains("RaceChrono Pro CSV v3"))
    }

    @Test func aRecordingReadAsItsOwnSessionSaysSoAndWhenItBegan() {
        let began = Date(timeIntervalSince1970: 1_700_000_000)
        let time = began.formatted(date: .abbreviated, time: .shortened)
        let own = clip("GX010007.MP4", madeSession: true, at: began).line
        #expect(own.contains("no logger session at that time, so a session of its own"))
        #expect(own.contains(time), "two sessions of a day are told apart by when they began")
        let matched = clip("GX010001.MP4", at: began).line
        // #757: "the picture of" outlived #665; a clip goes with its session, as the day's Clips say.
        #expect(matched.contains(": goes with the session Test Circuit, ") && matched.contains(time), "\(matched)")
        #expect(!matched.contains("picture"))
        #expect(clip("GX010001.MP4").addedEntry == nil, "a session's clip adds no session")
    }

    /// #928: each recording's line says how it was lined up with its session.
    @Test func aRecordingSaysHowItWasLinedUp() {
        let began = Date(timeIntervalSince1970: 1_700_000_000)
        var session = entry("log.csv", at: began)
        session.durationSeconds = 1_200
        func line(
            clock: String?, startingAt second: Double, by match: ClipRecord.Match,
            _ change: (inout ClipRecord) -> Void = { _ in }
        ) -> String {
            var record = ClipRecord(
                path: "/day/GX010001.MP4", byteCount: 1, fingerprint: "x", durationSeconds: 300,
                recordedAt: began.addingTimeInterval(second), clock: clock, sessionID: session.id, matchedBy: match)
            change(&record)
            return TrackDayImport.Report(
                url: URL(fileURLWithPath: "/day/GX010001.MP4"), outcome: .clip(record, session: session)
            ).line
        }
        #expect(
            line(clock: "GoPro GPS clock", startingAt: 60, by: .clock)
                .hasSuffix("; lined up by the camera's clock (GoPro GPS clock)"))
        #expect(
            line(clock: "file date", startingAt: 60, by: .clock)
                .hasSuffix("; lined up by the file's date, as the camera kept no clock"))
        let waiting = line(clock: "file date", startingAt: 86_400 * 3, by: .onlySessionWithoutClip)
        #expect(waiting.contains("its clock said another day"))
        #expect(
            waiting.hasSuffix(
                "; not lined up with it yet: its sound and movement are matched when you first watch it"))
        #expect(clip("GX010007.MP4", madeSession: true, at: began).line.hasSuffix("so there is nothing to line up"))
        // On its day already: the line-up the logbook has, or nothing for one with no session.
        var known = ClipRecord(path: "/day/GX010001.MP4", byteCount: 1, fingerprint: "x", sessionID: session.id)
        known.lineUpByHand(at: 12)
        let url = URL(fileURLWithPath: known.path)
        #expect(
            TrackDayImport.Report(url: url, outcome: .clipAlreadyThere(known), clipSession: session).line
                == "GX010001.MP4 — video already on the day; lined up by hand")
        #expect(
            TrackDayImport.Report(url: url, outcome: .clipAlreadyThere(known)).line
                == "GX010001.MP4 — video already on the day")
    }

    @Test func anEmptyVideoIsSaidToBeEmptyAndWhatToDo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "empty-clip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let empty = folder.appending(path: "GX010001.MP4")
        try Data().write(to: empty)
        let logbook = Logbook(directory: folder.appending(path: "logbook"))
        let reports = await TrackDayImport.run([empty], into: logbook)
        let line = try #require(reports.first).line
        #expect(line == "GX010001.MP4 — could not be read: the file is empty; copy it from the camera's card again")
        #expect(logbook.entries().isEmpty && logbook.days().isEmpty)
    }

    @Test func progressSaysWhichFileOfHowMany() {
        let step = TrackDayImport.Step(index: 2, count: 20, name: "session_3.csv")
        #expect(step.sentence == "Reading 3 of 20: session_3.csv…")
    }

    // MARK: - #757

    private func there(_ name: String) -> TrackDayImport.Report {
        TrackDayImport.Report(url: URL(fileURLWithPath: "/day/\(name)"), outcome: .alreadyThere(entry(name)))
    }

    private func clipThere(_ name: String) -> TrackDayImport.Report {
        TrackDayImport.Report(
            url: URL(fileURLWithPath: "/day/\(name)"),
            outcome: .clipAlreadyThere(ClipRecord(path: "/day/\(name)", byteCount: 1, fingerprint: name)))
    }

    /// A folder added a second time read "0 sessions added, 7 clips, 9 already in the logbook":
    /// seven clips added, when none was.
    @Test func aFolderAddedAgainSaysNothingNewWasAdded() {
        let again = (1...9).map { there("log\($0).csv") } + (1...7).map { clipThere("GX01000\($0).MP4") }
        #expect(
            TrackDayImport.summary(of: again, chosenDay: nil)
                == "Nothing new was added: 9 sessions and 7 clips were already in the logbook.")
        #expect(
            TrackDayImport.summary(of: [there("a.csv")], chosenDay: nil)
                == "Nothing new was added: 1 session was already in the logbook.")
        let unread = TrackDayImport.Report(url: URL(fileURLWithPath: "/day/notes.csv"), outcome: .notRecognised)
        #expect(
            TrackDayImport.summary(of: [clipThere("a.MP4"), unread], chosenDay: nil)
                == "Nothing new was added: 1 clip was already in the logbook. 1 file not read.")
        #expect(TrackDayImport.summary(of: [unread], chosenDay: nil) == "Nothing was added: 1 file not read.")
    }

    @Test func clipsAddedAreCountedApartFromClipsAlreadyOnTheirDay() {
        let mixed = [added("a.csv"), there("b.csv"), clip("GX010001.MP4"), clipThere("GX010002.MP4")]
        #expect(
            TrackDayImport.summary(of: mixed, chosenDay: nil)
                == "1 session added, 1 clip added, 1 session and 1 clip already in the logbook.")
        // Clips alone: no "0 sessions added" before them.
        #expect(
            TrackDayImport.summary(of: [there("b.csv"), clip("GX010001.MP4")], chosenDay: nil)
                == "1 clip added, 1 session already in the logbook.")
        // A file left out at the question is not "not read".
        let left = TrackDayImport.Report(
            url: URL(fileURLWithPath: "/day/c.csv"),
            outcome: .waiting(
                TrackDayImport.Stray(
                    url: URL(fileURLWithPath: "/day/c.csv"), date: nil,
                    kind: .clip(
                        ClipRecord(path: "/day/c.MP4", byteCount: 1, fingerprint: "c")))))
        #expect(TrackDayImport.summary(of: [added("a.csv"), left], chosenDay: nil) == "1 session added, 1 left out.")
    }

    /// Stop (#757): the first line says how far the reading got, and the report says how to add
    /// the rest, which only the user guide said (#793).
    @Test func aStoppedReadingSaysHowManyFilesWereReadAndHowToAddTheRest() {
        let rest = "Add the same files again to add the rest; what is in already is not added twice."
        #expect(
            TrackDayImport.summary(of: [added("a.csv")], chosenDay: nil, stopped: (1, 3))
                == "Stopped after 1 of 3 files. 1 session added. " + rest)
        #expect(
            TrackDayImport.summary(of: [], chosenDay: nil, stopped: (0, 3))
                == "Stopped before any file was read. Nothing was added. Add the same files again to read them.")
        #expect(
            TrackDayImport.summary(of: [there("a.csv")], chosenDay: nil, stopped: (1, 2))
                == "Stopped after 1 of 2 files. Nothing new was added: 1 session was already in the logbook. "
                + rest)
        // Stopped during the last file (#845): it says so, and that every file was read.
        #expect(
            TrackDayImport.summary(of: [added("a.csv"), added("b.csv")], chosenDay: nil, stopped: (2, 2))
                == "Stopped after all 2 files were read: nothing was skipped. 2 sessions added.")
        #expect(
            TrackDayImport.summary(of: [added("a.csv")], chosenDay: nil, stopped: (1, 1))
                == "Stopped after the file was read: nothing was skipped. 1 session added.")
        // A reading that was not stopped says nothing of the kind.
        #expect(!TrackDayImport.summary(of: [added("a.csv")], chosenDay: nil).contains("again"))
    }
}

/// Whether what was chosen for Add Files was folders only, for the report of finding nothing in
/// them (#895).
@Suite("Folders chosen for Add Files (#895)")
struct ChosenFoldersTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ChosenFolders-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func file(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    @Test func oneFolderAndSeveral() throws {
        let day = try folder("Day")
        #expect(TrackDayImport.chosenFolders([day]) == 1)
        #expect(TrackDayImport.chosenFolders([day, try folder("Other Day")]) == 2)
    }

    @Test func filesAndFoldersMixedAreNotFolders() throws {
        #expect(TrackDayImport.chosenFolders([try folder("Day"), try file("session.csv")]) == 0)
        #expect(TrackDayImport.chosenFolders([try file("session.csv")]) == 0)
        #expect(TrackDayImport.chosenFolders([]) == 0)
    }

    @Test func aProjectPackageIsAFile() throws {
        // A directory on disk, a document in Finder.
        let project = try folder("Session.\(ProjectLocation.packageExtension)")
        #expect(TrackDayImport.chosenFolders([project]) == 0)
        #expect(TrackDayImport.chosenFolders([try folder("Old.\(ProjectLocation.legacyPackageExtension)")]) == 0)
        #expect(TrackDayImport.chosenFolders([try folder("Day"), project]) == 0)
    }

    @Test func aFolderThatIsNotThereIsNotAFolder() {
        #expect(TrackDayImport.chosenFolders([root.appendingPathComponent("Gone", isDirectory: true)]) == 0)
    }
}
