import Foundation

/// What a video says about having its laps from the Logbook (#934), in the status line and the inspector.
public enum LapsFollowingWording {
    /// The Logbook has other laps, sectors or turns than the video had, and the video has taken them.
    public static func followed(_ changes: [LapsRefresh]) -> String {
        let parts = changes.reduce(into: Set<LapsRefresh.Part>()) { $0.formUnion($1.parts) }
        let names: [(LapsRefresh.Part, String)] = [
            (.laps, "the lap timing"), (.sectors, "the sectors"), (.circuit, "the circuit"),
            (.turns, "the turn names"), (.edges, "the track's edges"),
        ]
        let changed = names.filter { parts.contains($0.0) }.map(\.1)
            .formatted(.list(type: .and).locale(Locale(identifier: "en")))
        return "This video followed the Logbook, where \(changed) changed."
    }

    /// Of a file just added, whose laps are its session's: at `place`, where it is known.
    public static func added(at place: String?, _ setup: SessionLapSetup) -> String {
        let has = [
            setup.runFinishLine != nil ? "start and finish" : setup.lapLine != nil ? "start/finish" : nil,
            (setup.sectors ?? SectorSpec()).cut != SectorSpec() ? "sectors" : nil,
            setup.turnNames.isEmpty && setup.cornerLabels.isEmpty ? nil : "turn names",
        ].compactMap(\.self)
        let taken = has.isEmpty ? nil : has.formatted(.list(type: .and).locale(Locale(identifier: "en")))
        switch (place, taken) {
        case (let place?, let taken?): return "Recognised \(place) and used the Logbook's \(taken)."
        case (let place?, nil): return "Recognised \(place)."
        case (nil, let taken?): return "Used the Logbook's \(taken)."
        case (nil, nil): return "The laps are the Logbook's."
        }
    }

    /// What relinking a file did, to its mapping (`MappingWording.relinked`) and to its laps.
    public static func relinked(_ file: String, _ outcome: RelinkedMapping, stopsLaps: Bool) -> String? {
        guard stopsLaps else { return MappingWording.relinked(file, outcome) }
        let laps = "It keeps the start/finish, the sectors and the turns it had, which you change in the inspector"
        guard outcome == .stopped else {
            return "“\(file)” is another file now and no longer has its laps from the Logbook. \(laps)."
        }
        return "“\(file)” is another file now and no longer follows the Logbook, for its laps or its mapping. \(laps), "
            + "and the mapping, which you change with Map Attributes… under the file's name."
    }

    /// Under the laps of a file that has them from the Logbook.
    public static let followsHere =
        "The laps, the sectors and the turn names are the session's in the Logbook. Change them there, and every video "
        + "of the session follows."
    /// The same of one timed in runs, whose lines are placed here.
    public static let followsRuns =
        "The start and the finish are placed here and kept on the session in the Logbook. The circuit and the turn "
        + "names are the Logbook's."
    /// Of one that could have them from there, while nothing times its session.
    public static let nothingYet =
        "Nothing times this session in the Logbook yet. What you set here is for this video, until a start/finish line "
        + "is placed there."
    /// The same, where the video knows its circuit and can keep what is set for it.
    public static let nothingYetAtCircuit =
        "Nothing times this session in the Logbook yet. What you set here is for this video. To keep it for the "
        + "circuit, choose Save Start/Finish, Sectors and Corner Names for This Track."
    /// Of one whose laps an earlier build kept with nothing noted, and nothing there is now gives them.
    public static let unknown =
        "The Logbook has laps of this session from an earlier version, and cannot tell what timed them. What you set "
        + "here is for this video, until a start/finish is chosen there."
    /// Of one whose circuit has a definition that cannot be read.
    public static let unreadable =
        "The settings the Logbook keeps for this circuit cannot be read, so the video keeps the laps, the sectors and "
        + "the turn names it had."
}
