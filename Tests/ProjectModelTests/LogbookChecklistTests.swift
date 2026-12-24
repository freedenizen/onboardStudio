import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

@Suite("The Logbook's Getting Started (#452)")
struct LogbookChecklistTests {
    static func entry(_ hash: String, car: String = "", month: Int = 9) -> LogbookEntry {
        LogbookEntry(
            file: .init(path: "/d/\(hash).csv", contentHash: hash, byteCount: 1, importerID: "x"),
            date: Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: month, day: 1)),
            car: car)
    }

    @Test func anEmptyLogbookHasEverythingAhead() {
        let empty = LogbookChecklist(entries: [], days: [], coached: false, sawProgress: false)
        #expect(!empty.hasSessions && !empty.carsNamed && !empty.madeVideo && !empty.coached)
        #expect(!empty.isComplete)
    }

    @Test func eachStepIsReadFromTheLogbookWhereItCanBe() {
        var made = Self.entry("a", car: "Miata")
        made.projects = [.init(path: "/p/a.onboardproj", name: "a")]
        var coachedEntry = Self.entry("b", car: "Miata")
        coachedEntry.coaching = CoachingSettings(dataInputID: InputID(coachedEntry.id))
        let partway = LogbookChecklist(entries: [made, Self.entry("c")], days: [], coached: false, sawProgress: false)
        #expect(partway.hasSessions)
        #expect(!partway.carsNamed, "a session with no car")
        #expect(partway.madeVideo)
        #expect(!partway.coached)

        let all = LogbookChecklist(entries: [made, coachedEntry], days: [], coached: false, sawProgress: true)
        #expect(all.carsNamed && all.coached)
        #expect(all.isComplete)
        // Coaching opened from the Logbook counts though the session kept no choices.
        #expect(LogbookChecklist(entries: [made], days: [], coached: true, sawProgress: true).isComplete)
    }

    /// #667: the step stayed open after a video had been exported, because only a project saved
    /// before its data file was added was ever listed on a session.
    @Test func anExportedVideoIsAVideoMadeWhetherOrNotItsProjectWasSaved() {
        var exported = Self.entry("a", car: "Miata")
        exported.exports = [.init(path: "/v/a.mp4", name: "a.mp4")]
        #expect(LogbookChecklist(entries: [exported], days: [], coached: false, sawProgress: false).madeVideo)
        #expect(!LogbookChecklist(entries: [Self.entry("b")], days: [], coached: false, sawProgress: false).madeVideo)
    }

    /// #864: Coaching walked to its end from a project (Video ▸ Coaching…) left *Be coached
    /// through a lap* open — only the Logbook's Coach… set the step's flag, and a project keeps its
    /// plan in the project rather than on the session. Opened on a project's data file it notes the
    /// same flag; a project with no data file for Coaching to read notes nothing.
    @Test func coachingOpenedOnAProjectsDataFileTicksTheCoachingStep() throws {
        let suite = "LogbookChecklistTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func checklist() -> LogbookChecklist {
            let coached = defaults.value(for: Preferences.logbookCoached)
            return LogbookChecklist(entries: [Self.entry("a")], days: [], coached: coached, sawProgress: false)
        }

        LogbookChecklist.noteCoaching(reading: nil, in: defaults)
        let video = Input(
            label: "clip", source: MediaReference(path: "/v/clip.mp4"), kind: .video(VideoInputSettings()))
        LogbookChecklist.noteCoaching(reading: video, in: defaults)
        #expect(!checklist().coached, "no data file, nothing coached")

        let data = Input(label: "log", source: MediaReference(path: "/d/a.csv"), kind: .data(DataInputSettings()))
        LogbookChecklist.noteCoaching(reading: data, in: defaults)
        #expect(checklist().coached)
        #expect(defaults.value(for: Preferences.logbookCoached), "the flag the Logbook's Coach… sets")
    }

    /// #864: the video step counts a project made from a session once it is saved — a project is
    /// listed on its session only once its document has a file (#667) — or a video exported from
    /// one. A session with neither is still ahead, however many projects were opened on it; one
    /// that has either keeps the tick.
    @Test func theVideoStepCountsASavedProjectOrAnExportAndNothingElse() {
        let untouched = Self.entry("a", car: "Miata")
        #expect(!LogbookChecklist(entries: [untouched], days: [], coached: true, sawProgress: true).madeVideo)

        var saved = untouched
        saved.projects = [.init(path: "/p/Session.onboardproj", name: "Session")]
        #expect(LogbookChecklist(entries: [untouched, saved], days: [], coached: false, sawProgress: false).madeVideo)

        var exported = untouched
        exported.exports = [.init(path: "/v/Session – Lap 3.mp4", name: "Session – Lap 3.mp4")]
        #expect(LogbookChecklist(entries: [exported], days: [], coached: false, sawProgress: false).madeVideo)
    }

    /// #667: the Circuit column showed the file's name for a session that names no circuit.
    @Test func aSessionThatNamesNoCircuitHasNoneToList() {
        let unnamed = Self.entry("morning-log")
        #expect(unnamed.circuitTitle == "morning-log", "still what the session is called")
        #expect(unnamed.namedCircuit.isEmpty)
        var named = Self.entry("b")
        named.trackName = "Thunderhill"
        #expect(named.namedCircuit == "Thunderhill")
        named.configuration = "West"
        #expect(named.namedCircuit == named.circuitTitle && named.namedCircuit.contains("West"))
        // A car park nobody named is called by its course, as the sidebar lists it.
        var run = Self.entry("c")
        run.course = CourseTag(name: "Course of 12 Oct 2026")
        #expect(run.namedCircuit == run.circuitTitle && !run.namedCircuit.isEmpty)
    }

    /// #891: Choose and Coach the Newest Session chose the day's last recording — the camera's own,
    /// made with no logger running, with no laps — and Coach… on it ticked the coaching step though
    /// Coaching had nothing to coach.
    @Test func theButtonsActOnTheNewestSessionWithACompleteLap() {
        var morning = Self.entry("morning", month: 3)
        morning.laps = [.init(number: 1, seconds: 100, isComplete: true)]
        var outOnly = Self.entry("out", month: 6)
        outOnly.laps = [.init(number: 1, seconds: 40, isComplete: false)]
        let camera = Self.entry("camera", month: 9)
        let entries = [camera, outOnly, morning]
        #expect(LogbookChecklist.newestSessionWithLaps(in: entries)?.file.contentHash == "morning")
        #expect(LogbookChecklist.newestSessionWithLaps(in: [camera, outOnly]) == nil, "nothing to choose")
        #expect(LogbookChecklist.coachingCounts(on: morning))
        #expect(!LogbookChecklist.coachingCounts(on: camera) && !LogbookChecklist.coachingCounts(on: outOnly))
    }

    /// #908: the newest session with laps was the one the Logbook rated GPS Poor, and Coaching went
    /// through it corner by corner. The buttons take the newest whose GPS can carry that advice.
    @Test func theButtonsPreferASessionWhoseGPSCanPlaceACorner() {
        func session(_ hash: String, month: Int, hertz: Double?) -> LogbookEntry {
            var entry = Self.entry(hash, month: month)
            entry.laps = [.init(number: 1, seconds: 100, isComplete: true)]
            entry.gps = hertz.map { GPSQuality(rateHertz: $0, precisionMeters: 1) }
            return entry
        }
        let poorNewest = session("poor", month: 9, hertz: 4)
        let goodOlder = session("good", month: 6, hertz: 25)
        let fairOlder = session("fair", month: 3, hertz: 7)
        let unjudged = session("unjudged", month: 8, hertz: nil)
        #expect(LogbookChecklist.newestSessionWithLaps(in: [poorNewest, goodOlder])?.file.contentHash == "good")
        #expect(LogbookChecklist.newestSessionWithLaps(in: [poorNewest, fairOlder])?.file.contentHash == "fair")
        // With none fit, the newest with laps, as before.
        #expect(LogbookChecklist.newestSessionWithLaps(in: [poorNewest])?.file.contentHash == "poor")
        // A session whose GPS was never judged counts as fit: an old Logbook chooses as it did.
        #expect(LogbookChecklist.newestSessionWithLaps(in: [unjudged, goodOlder])?.file.contentHash == "unjudged")
        #expect(unjudged.gpsCarriesCornerAdvice() && !poorNewest.gpsCarriesCornerAdvice())
        // The thresholds are the driver's (Settings ▸ GPS): with poor below 3 a second, 4 is fit.
        var lenient = GPSQuality.Options()
        lenient.poorRateHertz = 3
        #expect(
            LogbookChecklist.newestSessionWithLaps(in: [poorNewest, goodOlder], gps: lenient)?.file.contentHash
                == "poor")
    }

    /// #891: Coaching opened from a project on a session that has been read and has no complete lap
    /// leaves the step open, as the Logbook's Coach… does.
    @Test func coachingASessionWithNoCompleteLapLeavesTheStepOpen() throws {
        let suite = "LogbookChecklistTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = Input(label: "log", source: MediaReference(path: "/d/a.csv"), kind: .data(DataInputSettings()))
        LogbookChecklist.noteCoaching(reading: data, hasCompleteLap: false, in: defaults)
        #expect(!defaults.value(for: Preferences.logbookCoached))
        LogbookChecklist.noteCoaching(reading: data, hasCompleteLap: true, in: defaults)
        #expect(defaults.value(for: Preferences.logbookCoached))
    }

    @Test func theDayToNameIsTheNewestSessionWithNoCar() {
        let entries = [Self.entry("a", month: 3), Self.entry("b", month: 8), Self.entry("c", car: "GR86", month: 10)]
        #expect(LogbookChecklist.sessionWithoutCar(in: entries)?.file.contentHash == "b")
        #expect(LogbookChecklist.sessionWithoutCar(in: [Self.entry("d", car: "Miata")]) == nil)
    }
}
