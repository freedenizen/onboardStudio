import Foundation
import Testing

@testable import ProjectModel

@Suite("What a project is called before it is saved (#481, #467)")
struct ProjectNamingTests {
    /// The Logbook's own way of writing a day, whatever this Mac's language.
    private func day(_ iso: String) throws -> String { try #require(ProjectDetails.displayDate(iso)) }

    @Test func aSessionIsCalledAsTheLogbookListsIt() throws {
        let date = try #require(ProjectDetails.day("2026-09-22"))
        #expect(ProjectNaming.name(title: "Sonoma Raceway", date: date) == "Sonoma Raceway, \(try day("2026-09-22"))")
        // A session whose day is unknown is its circuit alone.
        #expect(ProjectNaming.name(title: "Sonoma Raceway", date: nil) == "Sonoma Raceway")
    }

    @Test func otherwiseTheDetailsSayWhereAndWhen() throws {
        let both = ProjectDetails(track: "Sonoma Raceway", car: "GR86", date: "2026-08-23")
        #expect(ProjectNaming.name(details: both) == "Sonoma Raceway, \(try day("2026-08-23"))")
        #expect(ProjectNaming.name(details: ProjectDetails(track: " Laguna Seca ")) == "Laguna Seca")
        #expect(ProjectNaming.name(details: ProjectDetails(date: "2026-08-23")) == (try day("2026-08-23")))
        // The car, the driver or a date that is not one do not name a project: it stays Untitled.
        #expect(ProjectNaming.name(details: ProjectDetails(car: "GR86", driver: "Alex")) == nil)
        #expect(ProjectNaming.name(details: ProjectDetails(track: "Thunderhill", date: "August")) == "Thunderhill")
        #expect(ProjectNaming.name(details: ProjectDetails()) == nil)
    }

    @Test func aSecondProjectOfTheSameNameIsNumbered() {
        let name = "Sonoma Raceway, Sep 22, 2026"
        #expect(ProjectNaming.numbered(name, taken: []) == name)
        #expect(ProjectNaming.numbered(name, taken: ["Untitled", name]) == "\(name) 2")
        #expect(ProjectNaming.numbered(name, taken: [name, "\(name) 2"]) == "\(name) 3")
        // A gap is filled, as Untitled's numbers are.
        #expect(ProjectNaming.numbered(name, taken: [name, "\(name) 3"]) == "\(name) 2")
    }

    @Test func aNameBecomesAFileName() {
        #expect(ProjectNaming.fileName("Sonoma Raceway, Sep 22, 2026") == "Sonoma Raceway, Sep 22, 2026")
        #expect(ProjectNaming.fileName("Club Day 2/3: Sonoma") == "Club Day 2-3- Sonoma")
        #expect(ProjectNaming.fileName("  ") == "Untitled")
    }
}

@Suite("A new project's name and an export's file name (#759)")
struct NewProjectAndExportNameTests {
    let utc = TimeZone(secondsFromGMT: 0) ?? .current
    let english = Locale(identifier: "en_US")

    /// Two sessions of one day make two projects of two names: the time each began is in them.
    @Test func twoSessionsOfOneDayHaveTwoNames() throws {
        let morning = try #require(ISO8601DateFormatter().date(from: "2026-09-22T09:05:00Z"))
        let afternoon = try #require(ISO8601DateFormatter().date(from: "2026-09-22T15:40:00Z"))
        let first = ProjectNaming.projectName(title: "Circuit", date: morning, timeZone: utc, locale: english)
        let second = ProjectNaming.projectName(title: "Circuit", date: afternoon, timeZone: utc, locale: english)
        #expect(first != second)
        #expect(first.hasPrefix(ProjectNaming.name(title: "Circuit", date: morning) + ", "))
        #expect(first.hasSuffix("9.05\u{202F}AM") || first.hasSuffix("9.05 AM"), "\(first)")
        // A colon cannot stand in a file's name on a Mac, and the name is what Save suggests.
        #expect(!first.contains(":") && !second.contains(":"))
        // A session whose day is unknown is its circuit alone, as before.
        #expect(ProjectNaming.projectName(title: "Circuit", date: nil) == "Circuit")
    }

    @Test func anExportOfOneLapSaysWhichLap() {
        #expect(ProjectNaming.exportName(base: "Circuit", range: .laps(first: 3, last: 3)) == "Circuit – Lap 3")
        #expect(ProjectNaming.exportName(base: "Circuit", range: .laps(first: 3, last: 5)) == "Circuit – Laps 3–5")
        #expect(
            ProjectNaming.exportName(base: "Circuit", range: .laps(first: 2, last: 2), runs: true) == "Circuit – Run 2")
    }

    /// The sheet starts a lap range on the best lap, by its number: the name says that number.
    @Test func theBestLapIsNamedByItsNumber() {
        let best = 7
        #expect(ProjectNaming.exportName(base: "Circuit", range: .laps(first: best, last: best)) == "Circuit – Lap 7")
    }

    @Test func theWholeSessionOrARangeIsTheProjectsName() {
        #expect(ProjectNaming.exportName(base: "Circuit", range: .whole) == "Circuit")
        #expect(ProjectNaming.exportName(base: "Circuit", range: .span(start: 10, end: 40)) == "Circuit")
    }
}

@Suite("What a video's crop is, in a line (#759)")
struct PictureSummaryTests {
    @Test func aWholePictureSaysSo() {
        #expect(VideoInputSettings().pictureSummary == "Whole picture")
        #expect(!VideoInputSettings().hasPictureChanges)
    }

    @Test func edgesTurnAndFlipAreEachSaid() {
        var settings = VideoInputSettings()
        settings.crop = CropInsets(top: 0.125, bottom: 0.125)
        #expect(settings.pictureSummary == "Top 13%, bottom 13%")
        settings.rotation = 90
        settings.mirror = Mirror(horizontal: true)
        #expect(settings.pictureSummary == "Top 13%, bottom 13% · turned 90° · flipped horizontally")
        #expect(settings.hasPictureChanges)
        var turned = VideoInputSettings()
        turned.rotation = 180
        #expect(turned.pictureSummary == "Turned 180°")
    }
}

/// A project made from a Logbook session and brought back after the app ended had a shorter title
/// (#845): the session's name, with the time it began, lived only in the window, and the project
/// came back called by its Details. The name is kept in the project now.
@Suite("A draft's name survives the app ending (#845)")
struct DraftNameTests {
    @Test func theSessionsNameIsTheTitleAndOutlivesTheWindow() throws {
        var project = Project(details: ProjectDetails(track: "Sonoma Raceway", car: "GR86", date: "2026-09-22"))
        let byDetails = try #require(ProjectNaming.untitledName(of: project))
        project.draftName = "Sonoma Raceway, Sep 22, 2026, 3.15 PM"
        #expect(ProjectNaming.untitledName(of: project) == "Sonoma Raceway, Sep 22, 2026, 3.15 PM")
        // What the autosaved copy holds, read back as the app reopens it.
        let reopened = try Project.decode(try project.encoded())
        #expect(ProjectNaming.untitledName(of: reopened) == "Sonoma Raceway, Sep 22, 2026, 3.15 PM")
        // A project without one — every project saved before, and any not made from a session —
        // is called by its Details, as it was.
        project.draftName = nil
        #expect(ProjectNaming.untitledName(of: try Project.decode(try project.encoded())) == byDetails)
        #expect(ProjectNaming.untitledName(of: Project()) == nil)
    }

    /// Once the project has a file the file names it, and the session's name goes: a duplicate
    /// of the saved project would otherwise be called by it.
    @Test func theNameGoesOnceTheProjectHasAFile() {
        var project = Project(details: ProjectDetails(track: "Sonoma Raceway", car: "GR86", date: "2026-09-22"))
        project.draftName = "Sonoma Raceway, Sep 22, 2026, 3.15 PM"
        #expect(ProjectNaming.draftName(of: project, hasFile: false) == project.draftName)
        #expect(ProjectNaming.draftName(of: project, hasFile: true) == nil)
        var saved = project
        saved.draftName = ProjectNaming.draftName(of: project, hasFile: true)
        // A copy of it, untitled again, is called by its Details.
        #expect(ProjectNaming.untitledName(of: saved) == ProjectNaming.name(details: project.details))
    }

    /// Undo goes back past the first edits of a project made from a session; its name stays.
    @Test func anEarlierSnapshotKeepsTheName() {
        let before = Project()
        var now = before
        now.draftName = "Sonoma Raceway, Sep 22, 2026, 3.15 PM"
        #expect(before.keepingRecords(of: now).draftName == now.draftName)
    }
}
