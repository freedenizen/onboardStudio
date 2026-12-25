import Foundation
import ProjectModel
import TelemetryKit

/// Files that say they are from another day than the one chosen (#456). A chosen day used to take
/// every file it was given: last month's folder, or the parent of several days, went onto one day
/// and one circuit without a word. Now such a file is read and kept back, the sheet asks, and
/// `place` files it where the user said.
extension TrackDayImport {
    /// What `run` does with a file that is not from the chosen day.
    public enum Strays: Sendable {
        /// Onto the chosen day whatever the file says: the answer "add them to this day", and
        /// what `onboard logbook add --day` asks for by naming the day.
        case ontoTheDay
        /// Read and kept back — `Outcome.waiting` — until `place` is told where.
        case kept
    }

    /// A session read from its file and not yet filed: the entry as the file alone describes it —
    /// its circuit only when the trace was recognised, no car — and the driver the file names.
    struct Reading: Sendable, Equatable {
        var entry: LogbookEntry
        var fileDriver: String?
    }

    /// What is kept of a file that waits: the session as read, or the clip as probed.
    enum Kept: Sendable, Equatable {
        case session(Reading)
        case clip(ClipRecord)
    }

    /// A file read for a chosen day that is dated another day, or lies at another circuit.
    public struct Stray: Sendable, Equatable {
        public let url: URL
        /// The file's own date, when it is not the chosen day.
        public let date: Date?
        /// The circuit the file's trace lies at, when it is not the chosen day's.
        public let circuit: String?
        /// With no day chosen (#655): the day the other files went on, which this one alone is
        /// not dated. `nil` for a file read for a chosen day.
        public let rest: TrackDay?
        let kind: Kept

        public var isClip: Bool { if case .clip = kind { true } else { false } }

        /// "dated Aug 23, 2026, not this day's date": what the file says that the day does not.
        public var reason: String {
            let dated = date.map { "dated \($0.formatted(date: .abbreviated, time: .omitted))" }
            if rest != nil { return "\(dated ?? "not dated"), not the date of the other files" }
            let place = circuit.map { "at \($0)" }
            switch (dated, place) {
            case (let dated?, let place?): return "\(dated) \(place), not this day's date or circuit"
            case (let dated?, nil): return "\(dated), not this day's date"
            case (nil, let place?): return "\(place), not this day's circuit"
            case (nil, nil): return "not this day's"
            }
        }

        /// "3 of these 16 files are not from Nov 9, 2026 · Sonoma Raceway.": what the sheet asks
        /// about, `count` of the `files` it read for the day labelled `day`. One file is named
        /// (#757): "1 of these 16 files is not from …: GX010042.MP4."
        public static func headline(_ count: Int, of files: Int, day: String, name: String? = nil) -> String {
            let named = name.map { ": \($0)." } ?? "."
            if count == files {
                return files == 1
                    ? "This file is not from \(day)\(named)" : "None of these \(files) files is from \(day)."
            }
            let verb = count == 1 ? "is" : "are"
            return "\(count) of these \(files) files \(verb) not from \(day)\(count == 1 ? named : ".")"
        }

        /// What can be done with them, under the headline. `chosen` is a day chosen before the
        /// files; without one the day in the headline is the one the other files went on.
        public static func explanation(_ count: Int, chosen: Bool = true) -> String {
            let (each, them, days) =
                count == 1 ? ("It says", "it", "its own day") : ("Each says", "them", "their own days")
            guard chosen else {
                return "\(each) below what is different. Put \(them) on \(days), or add \(them) to the day of the "
                    + "other files: the answer for a logger or a camera whose clock was wrong."
            }
            return "\(each) below what is different. Put \(them) on \(days), as Add Files does when no day is "
                + "chosen, or add \(them) to this day anyway: the answer for a logger or a camera whose clock was "
                + "wrong."
        }

        /// The button that puts them on the day in the headline: the one chosen, or the others'.
        public static func addTitle(chosen: Bool) -> String { chosen ? "Add to This Day" : "Add to That Day" }

        /// Its help tag.
        public static func addHelp(chosen: Bool) -> String {
            chosen
                ? "For a logger or camera whose clock was wrong: the day you chose decides"
                : "For a logger or camera whose clock was wrong: the day of the other files decides"
        }

        /// A file with no day chosen for it, as read: `rest` is filled in when it is asked about.
        init(url: URL, date: Date?, kind: Kept, rest: TrackDay? = nil) {
            self.url = url
            self.date = date
            circuit = nil
            self.rest = rest
            self.kind = kind
        }

        /// The session, if it is not `day`'s by its own account. A file with no date is not
        /// another day's, and a trace that no circuit was recognised in is not another circuit's:
        /// a log without GPS recorded that day belongs on it. A day whose circuit was typed
        /// rather than chosen from the catalogue is not compared — there is no telling.
        init?(_ reading: Reading, at url: URL, against day: TrackDay) {
            let date = reading.entry.date.flatMap { TrackDay.startOfDay($0) == day.date ? nil : $0 }
            var circuit: String?
            if let own = reading.entry.circuitID, let days = day.circuitID, own != days {
                circuit = CircuitCatalog.circuit(id: own)?.name ?? reading.entry.title
            }
            guard date != nil || circuit != nil else { return nil }
            self.url = url
            self.date = date
            self.circuit = circuit
            rest = nil
            kind = .session(reading)
        }

        /// The clip, if its clock says another day than `day`.
        init?(_ clip: ClipRecord, at url: URL, against day: TrackDay) {
            guard let recorded = clip.recordedAt, TrackDay.startOfDay(recorded) != day.date else { return nil }
            self.url = url
            date = recorded
            circuit = nil
            rest = nil
            kind = .clip(clip)
        }
    }

    /// Files the kept-back files now that the user has said where: onto `day` whatever they say,
    /// or — with no day — as `run` files a batch when no day is chosen. Nothing is read again
    /// except a clip's own GPS, when no session is its.
    ///
    /// With no day, files read for a chosen day go through the rule for a file dated away from the
    /// rest (#655, #752): one that is alone on its date, when the others' dated files are of one
    /// day, comes back `.waiting` with `rest` set to that day, so the sheet can ask about it. Each
    /// went on the day its own date said, and a recording from a camera whose clock was wrong
    /// became a track day of its own. A file that has been asked about that once — its `rest` is
    /// set — goes on its own day, and is not asked about again.
    public static func place(
        _ strays: [Stray], onto day: TrackDay?, into logbook: Logbook, tracks: TrackLibrary? = nil,
        car: String? = nil, driver: String? = nil, shortestSession: Double = TrackDayImport.shortestSession
    ) -> [Report] {
        let batch = Batch(tracks: tracks, car: car, driver: driver, day: day, shortestSession: shortestSession)
        guard day == nil else { return placeEach(strays, into: logbook, batch: batch) }
        let asked = strays.filter { $0.rest != nil }
        return placeApart(strays.filter { $0.rest == nil }, into: logbook, batch: batch)
            + placeEach(asked, into: logbook, batch: batch)
    }

    /// Each file onto the batch's day, else onto the day its own date and circuit say.
    static func placeEach(_ strays: [Stray], into logbook: Logbook, batch: Batch) -> [Report] {
        var reports: [Report] = []
        // The sessions before the clips, as `run` has them, so a clip and its log pair up.
        for stray in strays {
            guard case .session(let reading) = stray.kind else { continue }
            // The same bytes filed since they were read — the file given twice — are not filed again.
            var filed: Filed
            if let existing = logbook.entry(forContentHash: reading.entry.file.contentHash) {
                filed = Filed(outcome: .alreadyThere(existing))
            } else {
                filed = file(reading, into: logbook, batch: batch)
            }
            reports.append(report(filed, for: stray.url, chosen: batch.day, logbook: logbook))
        }
        for stray in strays {
            guard case .clip(let clip) = stray.kind else { continue }
            var filed: Filed
            if let known = knownClip(clip, in: logbook) {
                filed = Filed(outcome: .clipAlreadyThere(known))
            } else {
                filed = fileClipOrSayWhy(clip, first: stray.url, into: logbook, batch: batch)
            }
            reports.append(report(filed, for: stray.url, chosen: batch.day, logbook: logbook))
        }
        return reports
    }

    /// Files read for a chosen day, filed with no day as `runApart` files a batch (#752): by the
    /// date each was read with — `Stray.date` is `nil` for a file that is a stray by its circuit
    /// alone — the sessions before the clips.
    static func placeApart(_ strays: [Stray], into logbook: Logbook, batch: Batch) -> [Report] {
        let ordered = strays.filter { !$0.isClip } + strays.filter(\.isClip)
        var apart = Apart(logbook: logbook, batch: batch, count: ordered.count)
        for (index, stray) in ordered.enumerated() {
            switch stray.kind {
            case .session(let reading):
                // The same bytes filed since they were read — the file given twice.
                if let existing = logbook.entry(forContentHash: reading.entry.file.contentHash) {
                    let filed = Filed(outcome: .alreadyThere(existing))
                    apart.reports[index] = report(filed, for: stray.url, chosen: nil, logbook: logbook)
                } else {
                    apart.take(stray.kind, dated: reading.entry.date, at: stray.url, index: index)
                }
            case .clip(let clip):
                if let known = knownClip(clip, in: logbook) {
                    let filed = Filed(outcome: .clipAlreadyThere(known))
                    apart.reports[index] = report(filed, for: stray.url, chosen: nil, logbook: logbook)
                } else {
                    apart.take(stray.kind, dated: clip.recordedAt, at: stray.url, index: index)
                }
            }
        }
        return apart.finish()
    }

    /// The clip already on a day of the logbook, known by its fingerprint.
    ///
    /// A plain loop over a named array, on purpose (#653). Written as
    /// `logbook.days().lazy.compactMap { $0.clips.first { … } }.first`, an optimised build freed the
    /// days before the record found in them had been copied out: the copy read freed memory, and
    /// the app went down with a corrupted heap a moment later — every time a folder already in the
    /// logbook was added again. A debug build keeps the array alive, so no test saw it.
    static func knownClip(_ clip: ClipRecord, in logbook: Logbook) -> ClipRecord? {
        knownClip(fingerprint: clip.fingerprint, in: logbook)
    }

    /// The same, by the fingerprint alone (`ClipMatcher.fingerprint(of:)`).
    static func knownClip(fingerprint: String, in logbook: Logbook) -> ClipRecord? {
        let days = logbook.days()
        for day in days {
            if let known = day.clips.first(where: { $0.fingerprint == fingerprint }) { return known }
        }
        return nil
    }

    /// A camera recording onto its day (#394): the chosen one, else the day its clock says.
    /// Matched against the day's sessions; a clip with GPS that matches none is read as a session
    /// of its own first, as it was before days existed, and then goes with that session — unless
    /// it is a few seconds that time no lap (`isMomentFilmed`, #790), which stays a clip.
    ///
    /// The clock is tried first, against the sessions' own times, as always: a folder of another
    /// day put on a chosen day keeps each recording with the session its clock overlaps. A recording
    /// whose clock overlaps no session of a chosen day, and says another day than the day's, is
    /// taken to have a wrong clock (#757): the user put it on this day anyway. It goes with the one
    /// session from a logger on the day that has no clip, if there is exactly one; else it is kept
    /// on the day for the user to assign — not read as a session of its own, which would leave the
    /// session it filmed without it, and not given to a day's only session that has its clip
    /// already. A day with no session from a logger at all is matched as any other: a day filmed
    /// with a camera alone still gets its sessions.
    static func fileClip(_ record: ClipRecord, first: URL, into logbook: Logbook, batch: Batch) throws -> Filed {
        var clip = record
        var day: TrackDay
        if let chosen = batch.day {
            day = logbook.day(id: chosen.id) ?? chosen
        } else {
            // The day the clock says, among the days with sessions then; else one of its own.
            day = try logbook.day(on: clip.recordedAt ?? Date(), car: batch.car ?? "", driver: batch.driver ?? "")
        }
        var sessions = logbook.sessions(of: day)
        var matched = ClipMatcher.match(clip, to: sessions)
        var notes: [String] = []
        var madeSession = false
        let loggers = sessions.filter { !$0.isCameraRecording }
        let saysAnotherDay = clip.recordedAt.map { TrackDay.startOfDay($0) != day.date } ?? false
        if batch.day != nil, saysAnotherDay, matched?.by != .clock, !loggers.isEmpty {
            // Not by the day's only session either: that fallback is for a clip with no clock.
            let filmed = Set(day.clips.compactMap(\.sessionID))
            let bare = loggers.filter { !filmed.contains($0.id) }
            if bare.count == 1, let only = bare.first {
                matched = (only.id, .onlySessionWithoutClip)
            } else {
                matched = nil
                notes.append(
                    "its clock said another day, and "
                        + (bare.isEmpty
                            ? "every session of this day has its clip already"
                            : "\(bare.count) sessions of this day have no clip"))
            }
        } else if matched == nil, clip.hasGPS {
            // The day is settled by now, so the clip's own session is not asked about again.
            var onDay = batch
            onDay.day = day
            onDay.strays = .ontoTheDay
            // The whole recording is read through for it, which a long one takes a while over.
            tell(.videoGPS)
            switch read(first, in: logbook, batch: onDay) {
            case .read(let reading) where isMomentFilmed(reading.entry, clip: clip, shortest: batch.shortestSession):
                // A few seconds that time nothing: kept on the day as a clip, not a session (#790).
                notes.append("too short to be a session of its own, and no session at that time")
            case .read(let reading):
                if case .added(let own) = file(reading, into: logbook, batch: onDay).outcome {
                    matched = (own.id, .clock)
                    sessions.append(own)
                    madeSession = true
                }
            case .done: break
            }
        }
        clip.sessionID = matched?.id
        clip.matchedBy = matched?.by
        day = logbook.day(id: day.id) ?? day
        day.clips.append(clip)
        try logbook.saveDay(day)
        let session = matched.flatMap { id, _ in sessions.first { $0.id == id } }
        return Filed(outcome: .clip(clip, session: session), madeSession: madeSession, notes: notes)
    }

    /// A recording read as a session that would have no laps and no runs, and runs for less than
    /// `shortest` seconds (#790): a moment filmed, not a session. Its length is the session read
    /// from it, else the recording's; one whose length nothing gives is a session, as before.
    static func isMomentFilmed(_ entry: LogbookEntry, clip: ClipRecord, shortest: Double) -> Bool {
        guard entry.laps.isEmpty, !entry.isRuns, let seconds = entry.durationSeconds ?? clip.durationSeconds else {
            return false
        }
        return seconds < shortest
    }

    /// Files a session as read: onto the batch's day — with its circuit when the file has none,
    /// its car, its driver and its conditions — else onto the day its own date and circuit say.
    static func file(_ reading: Reading, into logbook: Logbook, batch: Batch) -> Filed {
        do {
            var entry = reading.entry
            let day = batch.day
            var tookDayCircuit = entry.circuitID == nil && day?.circuitID != nil
            if entry.circuitID == nil { entry.circuitID = day?.circuitID }
            // A day whose circuit was typed lends its name the same way (#455): the session was
            // listed under a circuit named after its file, on a day that said where it was.
            if LogbookFilter.venueKey(of: entry).isEmpty, let name = day?.trackName, !name.isEmpty {
                entry.trackName = name
                tookDayCircuit = true
            }
            let previous = entry.circuitID.flatMap { id in logbook.entries().first { $0.circuitID == id } }
            let dayCar = day.flatMap { $0.car.isEmpty ? nil : $0.car }
            let dayDriver = day.flatMap { $0.driver.isEmpty ? nil : $0.driver }
            entry.car = batch.car ?? dayCar ?? previous?.car ?? ""
            entry.driver = batch.driver ?? dayDriver ?? reading.fileDriver ?? previous?.driver ?? ""
            // The same drive from another file — RaceChrono's CSV beside its .rcz — is not a second
            // session (#465). Before the day, so a refused file makes no day either.
            if let twin = logbook.entry(sameSessionAs: entry) { return Filed(outcome: .sameSession(twin)) }
            // It was read as the file is; the Logbook reads its sessions through an attribute mapping
            // (#931), and may know the drive only by the distance that gives.
            let mappings = logbook.mappings()
            if LogbookReferences.readFigures(of: &entry, through: mappings, tracks: batch.tracks) == .read,
                let twin = logbook.entry(sameSessionAs: entry)
            {
                return Filed(outcome: .sameSession(twin))
            }
            if let day {
                // Onto the chosen day, with its conditions as the session's to begin with.
                entry.trackDayID = day.id
                entry.takePenalty(from: day)
                if entry.conditions.isEmpty { entry.conditions = day.conditions }
            } else {
                let found = try logbook.assignDay(to: &entry)
                // A day that says what was driven says it for a session that joins it later (#489),
                // rather than the car of whichever session at the circuit came before, or none.
                if batch.car == nil, !found.car.isEmpty { entry.car = found.car }
                if batch.driver == nil, reading.fileDriver == nil, !found.driver.isEmpty { entry.driver = found.driver }
            }
            // What the car usually runs, when nothing says otherwise (#559).
            logbook.applyStartingSetup(to: &entry.conditions, car: entry.car)
            // Its day may have named another car, with a mapping of its own (#931).
            LogbookReferences.readFigures(of: &entry, through: mappings, tracks: batch.tracks)
            try logbook.save(entry)
            return Filed(outcome: .added(entry), tookDayCircuit: tookDayCircuit)
        } catch {
            return Filed(outcome: .failed(reason(error)))
        }
    }
}
