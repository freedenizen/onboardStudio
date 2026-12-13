import Foundation

/// What a project is called before it is saved (#481, #467): the title of its window, the name Save
/// suggests, and the name of a video exported from it. A project made from a Logbook session is
/// called by the session as the Logbook lists it — "Sonoma Raceway, Sep 22, 2026" — and any other
/// by its Details when they say where or when. A saved project is called by its file.
public enum ProjectNaming {
    /// "Sonoma Raceway, Sep 22, 2026": a session as the Logbook lists it, its title alone when the
    /// day is unknown.
    public static func name(title: String, date: Date?) -> String {
        guard let date else { return title }
        return "\(title), \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    /// What a new project made from a Logbook session is called (#759): the session as the Logbook
    /// lists it and the time it began, in this Mac's short time format — "Sonoma Raceway, Sep 22,
    /// 2026, 3.15 PM" — so that two sessions of one day make two projects of two names. The name
    /// is also what Save suggests, and a colon cannot stand in a file's name on a Mac (the Finder
    /// shows it as a slash), so the time's colons are full stops, as the time is written in many
    /// languages. Only a new project's name; a saved project is called by its file.
    public static func projectName(
        title: String, date: Date?, timeZone: TimeZone = .current, locale: Locale = .current
    ) -> String {
        let base = name(title: title, date: date)
        guard let date else { return base }
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        let time = date.formatted(style).replacingOccurrences(of: ":", with: ".")
        return "\(base), \(time)"
    }

    /// What `project` is called until it is saved: the session it was made from, else its Details
    /// when they say where or when; `nil` leaves it "Untitled" (#481). The session's name is kept
    /// in the project, so a project brought back after the app ended keeps the title it had,
    /// rather than the shorter one its Details give (#845).
    public static func untitledName(of project: Project) -> String? {
        if let draft = project.draftName, !draft.isEmpty { return draft }
        return name(details: project.details)
    }

    /// The session's name a project keeps (#845): none once it has a file, which names it from
    /// then on. Kept past that, a duplicate of the saved project, or a copy of it reopened as a
    /// new one, would be called by the session the file has replaced.
    public static func draftName(of project: Project, hasFile: Bool) -> String? {
        hasFile ? nil : project.draftName
    }

    /// From a project's Details: the track and the day when both are given, else whichever is;
    /// `nil` when neither is, and the project stays "Untitled".
    public static func name(details: ProjectDetails) -> String? {
        let track = details.track.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = ProjectDetails.displayDate(details.date)
        switch (track.isEmpty ? nil : track, day) {
        case (let track?, let day?): return "\(track), \(day)"
        case (let track?, nil): return track
        case (nil, let day?): return day
        case (nil, nil): return nil
        }
    }

    /// `name`, or "name 2", "name 3"… — the first that no other open project is called, as a second
    /// Untitled is "Untitled 2".
    public static func numbered(_ name: String, taken: Set<String>) -> String {
        guard taken.contains(name) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }

    /// The name an export of `range` suggests, before its extension (#467, #759): the project's
    /// name, and when what is exported is laps, which — "Sonoma Raceway – Lap 3", "… – Laps 3–5";
    /// `runs` when the file is timed in runs (#552). The whole project, a time span and in to out
    /// are the project's name alone. The best lap is named by its number, as any other.
    public static func exportName(base: String, range: ExportRange, runs: Bool = false) -> String {
        guard case .laps(let first, let last) = range else { return base }
        let noun = runs ? "Run" : "Lap"
        return first == last ? "\(base) – \(noun) \(first)" : "\(base) – \(noun)s \(first)–\(last)"
    }

    /// `name` as the name of a file: a slash or a colon, which the file system and the Finder each
    /// read as a separator, becomes a hyphen, and nothing at all becomes "Untitled".
    public static func fileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : cleaned
    }
}
