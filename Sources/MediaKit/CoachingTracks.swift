import Foundation
import ProjectModel
import TelemetryKit

/// Builds the coaching track of every data input for a compile (#323): each input's laps
/// against the project's coaching reference, or the session's best lap when the project has not
/// chosen one; a reference from another input is read across sessions.
enum CoachingTracks {
    /// How the Logbook's lap an input is read against is read, for the input that follows the Logbook's
    /// mapping (#933); empty when the reference is not from the Logbook.
    static func readings(
        for project: Project, allSessions: AttributeMappingTable
    ) -> [InputID: LogbookLapReading] {
        guard let settings = project.coaching, case .logbook(let entryID, _) = settings.reference,
            let input = project.input(settings.dataInputID), input.dataSettings?.logbookMapping != nil
        else { return [:] }
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        guard let entry = logbook.entry(id: entryID),
            let reading = LogbookLapReading(of: entry, for: input, in: logbook, allSessions: allSessions)
        else { return [:] }
        return [input.id: reading]
    }

    /// `readings` is what `readings(for:allSessions:)` gives for the same project; without it, that is
    /// asked for with the mapping in Settings.
    static func make(
        for project: Project, sessions: [InputID: TelemetrySession],
        readings given: [InputID: LogbookLapReading]? = nil, previous: ProjectCompiler.LoadedProject?
    ) -> [InputID: CoachingTrack] {
        let readings = given ?? readings(for: project, allSessions: .inSettings())
        var tracks: [InputID: CoachingTrack] = [:]
        let settings = project.coaching
        // The notes are written in the app's speed unit: mph gives mph and feet, the rest km/h
        // and metres. The same reading the Coaching window makes.
        let appSpeedUnit =
            SpeedUnitSetting(rawValue: UserDefaults.standard.value(for: Preferences.speedUnit)) ?? .automatic
        let units = CoachingUnits.following(appSpeedUnit, legacyAutomatic: project.settings.legacyAutomaticUnits)
        // A project saved before #792 goes on calling the session's best lap what its video did.
        let bestPhrase = project.settings.legacyBestLapPhrase ? CoachingReference.legacySessionBestPhrase : nil
        for input in project.dataInputs {
            guard let session = sessions[input.id] else { continue }
            // Reuse when nothing it was read from changed: the inputs, their sessions and the
            // chosen reference, with the mapping it is read through. A session object is replaced on
            // re-import, so identity is enough.
            if let previous, previous.project.coaching == settings, previous.project.inputs == project.inputs,
                previous.coachingReadings[input.id] == readings[input.id],
                let cached = previous.coaching[input.id], previous.sessions[input.id]?.laps == session.laps,
                previous.sessions[input.id]?.duration == session.duration
            {
                tracks[input.id] = cached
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
                guard let (entry, profile) = logbookLap(number, of: entryID, for: input, as: readings[input.id])
                else {
                    track = CoachingTrack.make(
                        session: session, reference: .sessionBest, phrase: bestPhrase, units: units)
                    break
                }
                track = CoachingTrack.make(
                    session: session, reference: profile,
                    referencePhrase: LogbookReferences.phrase(for: entry, lap: number), sameSession: false,
                    units: units, options: options)
            }
            if let track { tracks[input.id] = track }
        }
        return tracks
    }

    /// A lap of a Logbook session, read as the input it is compared with is (#921): through its own
    /// session's chain when that input follows the Logbook's mapping (#933), and with none, as every video
    /// drew it before, when it does not. Without its circuit's line either way (#981).
    private static func logbookLap(
        _ number: Int?, of entryID: UUID, for input: Input, as reading: LogbookLapReading?
    ) -> (entry: LogbookEntry, profile: LapProfile)? {
        let logbook = Logbook(directory: ProjectCompiler.effectiveLogbookDirectory)
        let numbered = input.dataSettings?.legacyNumberedChannels ?? false
        guard let entry = logbook.entry(id: entryID),
            let other = LogbookReferences.loadForVideo(
                entry, mapping: reading?.mapping ?? AttributeMappingTable(), numberedChannels: numbered),
            let profile = LogbookReferences.profile(of: entry, lap: number, session: other)
        else { return nil }
        return (entry, profile)
    }
}
