import Foundation
import ProjectModel
import TelemetryKit

/// Builds the coaching track of every data input for a compile (#323): each input's laps
/// against the project's coaching reference, or the session's best lap when the project has not
/// chosen one; a reference from another input is read across sessions.
enum CoachingTracks {
    /// How the Logbook's lap an input is read against is read, for the input that follows the Logbook's
    /// mapping (#933), its laps (#934) or its processing (#935); empty when the reference is not from the Logbook.
    static func readings(
        for project: Project, allSessions: AttributeMappingTable
    ) -> [InputID: LogbookLapReading] {
        guard let settings = project.coaching, case .logbook(let entryID, _) = settings.reference,
            let input = project.input(settings.dataInputID), let data = input.dataSettings,
            data.readsOtherSessionsAsTheLogbook
        else { return [:] }
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        guard let entry = logbook.entry(id: entryID),
            let reading = LogbookLapReading(of: entry, for: input, in: logbook, allSessions: allSessions)
        else { return [:] }
        return [input.id: reading]
    }

    static func make(
        for project: Project, sessions: [InputID: TelemetrySession],
        readings given: [InputID: LogbookLapReading]? = nil, previous: ProjectCompiler.LoadedProject?
    ) -> [InputID: CoachingTrack] {
        makeWithHolders(for: project, sessions: sessions, readings: given, previous: previous).tracks
    }

    /// The tracks, and the session of the Logbook that each input read against one has its lap from.
    ///
    /// `readings` is what `readings(for:allSessions:)` gives for the same project; without it, that is
    /// asked for with the mapping in Settings.
    static func makeWithHolders(
        for project: Project, sessions: [InputID: TelemetrySession],
        readings given: [InputID: LogbookLapReading]? = nil, previous: ProjectCompiler.LoadedProject?
    ) -> (tracks: [InputID: CoachingTrack], holders: [InputID: UUID]) {
        let readings = given ?? readings(for: project, allSessions: .inSettings())
        var tracks: [InputID: CoachingTrack] = [:]
        var holders: [InputID: UUID] = [:]
        let (settings, units) = (project.coaching, notesUnits(for: project))
        // A project saved before #792 goes on calling the session's best lap what its video did.
        let bestPhrase = project.settings.legacyBestLapPhrase ? CoachingReference.legacySessionBestPhrase : nil
        for input in project.dataInputs {
            guard let session = sessions[input.id] else { continue }
            // Reuse when nothing it was read from changed: the inputs, the chosen reference with the mapping it is
            // read through, and the sessions, which a mapping of the project's or of every session's reads again
            // though the input is as it was (#988).
            if let previous, previous.project.coaching == settings, previous.project.inputs == project.inputs,
                previous.coachingReadings[input.id] == readings[input.id],
                let cached = previous.coaching[input.id],
                filesRead(for: input.id, settings).allSatisfy({ isSame(previous.sessions[$0], sessions[$0]) })
            {
                tracks[input.id] = cached
                holders[input.id] = previous.coachingHolders[input.id]
                continue
            }
            let own = settings?.dataInputID == input.id ? settings : nil
            let reference = own?.reference ?? .sessionBest
            var options = CoachingOptions()
            if own?.alignByPosition == true { options.alignment = .byPosition }
            let track: CoachingTrack?
            switch reference {
            case .sessionBest:
                track = CoachingTrack.make(
                    session: session, reference: .sessionBest, phrase: bestPhrase, units: units, options: options)
            case .lap(let number):
                track = CoachingTrack.make(session: session, reference: .lap(number), units: units, options: options)
            case .fastestRolling:
                track = CoachingTrack.make(session: session, reference: .fastestRolling, units: units, options: options)
            case .compositeOptimal:
                track = CoachingTrack.make(
                    session: session, reference: .compositeOptimal, units: units, options: options)
            case .otherInput(let id, let number):
                guard let other = sessions[id], let otherInput = project.input(id),
                    let lap = other.laps.first(where: { $0.number == number }),
                    let profile = LapProfile(lap: lap, in: other)
                else {
                    track = CoachingTrack.make(
                        session: session, reference: .sessionBest, phrase: bestPhrase, units: units)
                    break
                }
                track = CoachingTrack.make(
                    session: session, reference: profile, referencePhrase: "\(otherInput.label) lap \(number)",
                    sameSession: false, units: units, options: options)
            case .logbook(let entryID, let number):
                let held = logbookLap(number, of: entryID, for: input, as: readings[input.id])
                holders[input.id] = held?.entry.id
                guard let held, let profile = held.profile else {
                    track = CoachingTrack.make(
                        session: session, reference: .sessionBest, phrase: bestPhrase, units: units)
                    break
                }
                track = CoachingTrack.make(
                    session: session, reference: profile,
                    referencePhrase: LogbookReferences.phrase(for: held.entry, lap: held.named), sameSession: false,
                    units: units, options: options)
            }
            if let track { tracks[input.id] = track }
        }
        return (tracks, holders)
    }

    /// The data files whose sessions an input's coaching is read from: its own, and the one with the lap it is read
    /// against.
    private static func filesRead(for input: InputID, _ settings: CoachingSettings?) -> [InputID] {
        guard let settings, settings.dataInputID == input, case .otherInput(let other, _) = settings.reference else {
            return [input]
        }
        return [input, other]
    }

    /// Whether a file was read into the same laps and channels. Cheap while it was not read again: an array compared
    /// with a copy of itself is equal without a sample being looked at.
    private static func isSame(_ before: TelemetrySession?, _ now: TelemetrySession?) -> Bool {
        guard let before, let now else { return before == nil && now == nil }
        return before.laps == now.laps && before.duration == now.duration && before.channels == now.channels
    }

    /// The notes are written in the app's speed unit: mph gives mph and feet, the rest km/h and metres. The
    /// same reading the Coaching window makes.
    private static func notesUnits(for project: Project) -> CoachingUnits {
        let appSpeedUnit =
            SpeedUnitSetting(rawValue: UserDefaults.standard.value(for: Preferences.speedUnit)) ?? .automatic
        return CoachingUnits.following(appSpeedUnit, legacyAutomatic: project.settings.legacyAutomaticUnits)
    }

    /// A lap of a Logbook session a video is read against.
    private struct HeldLap {
        var entry: LogbookEntry
        /// The lap to name it by, where that is not the entry's best.
        var named: Int?
        /// `nil` where this mapping gives no distance to draw the session's laps by.
        var profile: LapProfile?
    }

    /// A lap of a Logbook session, read as the input it is compared with is (#921): as the Logbook lists it when
    /// that input follows the Logbook's laps (#994), through its own session's chain when it follows the
    /// Logbook's mapping (#933), and as every video drew it before when it follows neither.
    ///
    /// `nil` for a session without laps: one whose laps are its circuit's line's (#981), unless the input
    /// follows the Logbook's. With no `profile` it has laps, and this mapping gives no distance to draw them by.
    private static func logbookLap(
        _ number: Int?, of entryID: UUID, for input: Input, as reading: LogbookLapReading?
    ) -> HeldLap? {
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        guard let entry = logbook.entry(id: entryID),
            let read = LogbookLap(number, of: entry, for: input, as: reading)
        else { return nil }
        // Named as it is numbered there. A video that does not follow the Logbook's laps draws one of the
        // file's, whose numbers are not the entry's once a line times it (#934).
        let isListed = reading?.listed != nil
        let named = isListed ? read.lap?.number : number ?? (entry.lapTiming?.line == nil ? nil : read.lap?.number)
        return HeldLap(entry: entry, named: named, profile: read.profile)
    }
}
