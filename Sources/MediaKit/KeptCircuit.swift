import Foundation
import ProjectModel

/// What a step changed in the track library: the line, with the turns pinned for it, and the sectors. Each is put back,
/// or made again, only where it is still as the step left it: one changed since is another's.
struct KeptCircuit {
    let change: CircuitChange
    /// The definitions it changed as they were.
    private let earlier: [String: TrackDefinition]

    /// Parts of a circuit's definition, those of a change or some of them.
    struct Parts: OptionSet {
        let rawValue: Int
        static let line = Parts(rawValue: 1)
        static let sectors = Parts(rawValue: 2)
    }

    init(_ change: CircuitChange, in tracks: TrackLibrary) {
        self.change = change
        earlier = Dictionary(
            change.keys.compactMap { key in tracks.definition(id: key).map { (key, $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    private var lineBefore: LapLineSpec? { earlier[change.key]?.startFinish }
    private var sectorsBefore: SectorSpec { earlier[change.key]?.sectors.cut ?? SectorSpec() }

    private func sectors(in tracks: TrackLibrary) -> SectorSpec {
        tracks.definition(id: change.key)?.sectors.cut ?? SectorSpec()
    }

    /// Those that the circuit has as the change gave them, and no other since.
    func partsThere(in tracks: TrackLibrary) -> Parts {
        var parts: Parts = []
        if let line = change.line, tracks.definition(id: change.key)?.startFinish?.isSameLine(as: line) == true {
            parts.insert(.line)
        }
        if let given = change.sectors, sectors(in: tracks) == given.cut { parts.insert(.sectors) }
        return parts
    }

    /// Those that the circuit has as they were before the change, and none given to it since.
    func partsBefore(in tracks: TrackLibrary) -> Parts {
        var parts: Parts = []
        let now = tracks.definition(id: change.key)?.startFinish
        let isBefore = now.map { now in lineBefore.map(now.isSameLine) == true } ?? (lineBefore == nil)
        if change.line != nil, isBefore { parts.insert(.line) }
        if change.sectors != nil, sectors(in: tracks) == sectorsBefore { parts.insert(.sectors) }
        return parts
    }

    /// Gives the circuit `parts` of the change and pins the turns, all or nothing.
    func make(_ parts: Parts, in tracks: TrackLibrary) throws {
        try tracks.whole(change.keys) {
            // Before the line, so that nothing counts them from it meanwhile.
            if parts.contains(.line) {
                for pins in change.pinned { try tracks.pinTurns(pins.turns, id: pins.key) { pins.fresh } }
            }
            try tracks.setTiming(
                line: parts.contains(.line) ? change.line?.forCircuit(inPlaceOf: lineBefore) : nil,
                sectors: parts.contains(.sectors) ? change.sectors : nil, id: change.key
            ) { change.fresh }
            // With no definition and none to begin, nothing was written: the others would be read for a line not there.
            guard partsThere(in: tracks).isSuperset(of: parts) else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    /// Puts `parts` back, the turns with the line, all or nothing. Turns named since stay.
    func takeBack(_ parts: Parts, in tracks: TrackLibrary) throws {
        guard !parts.isEmpty else { return }
        try tracks.whole(change.keys) {
            try tracks.restoreTiming(
                of: earlier[change.key], id: change.key, line: parts.contains(.line), sectors: parts.contains(.sectors))
            guard parts.contains(.line) else { return }
            for pins in change.pinned where tracks.definition(id: pins.key)?.turnNames == pins.turns {
                try tracks.restoreTurns(of: earlier[pins.key], id: pins.key)
            }
        }
    }

    /// "The circuit's line has been placed elsewhere since", for `parts` that can no longer be put back or made again.
    static func changedSince(_ parts: Parts) -> String {
        parts.contains(.line)
            ? "The circuit's line has been placed elsewhere since" : "The circuit's sectors have been changed since"
    }

    /// Why `parts` were not made again, and what was.
    static func words(notRedone parts: Parts, redone: Parts) -> String {
        guard !redone.isEmpty else { return "\(changedSince(parts)), so nothing was redone." }
        return "\(changedSince(parts)), so only the \(redone.contains(.line) ? "line was" : "sectors were") redone."
    }
}

extension CircuitChange {
    /// What it changes.
    var parts: KeptCircuit.Parts {
        var parts: KeptCircuit.Parts = []
        if line != nil { parts.insert(.line) }
        if sectors != nil { parts.insert(.sectors) }
        return parts
    }

    /// What it changes of the circuit, for what could not be written.
    var what: String {
        switch (line != nil, sectors != nil) {
        case (true, true): "line and sectors"
        case (false, true): "sectors"
        default: "line"
        }
    }
}

extension CircuitTimingStep {
    /// What the circuit has of what this step gave it, when it was last made; nothing given to it since.
    func partsThere(in tracks: TrackLibrary) -> KeptCircuit.Parts {
        kept?.partsThere(in: tracks).intersection(made) ?? []
    }

    /// What the bar's words of it are about: the line, where that was moved, else the sectors.
    private var subject: KeptCircuit.Parts { made.contains(.line) ? .line : .sectors }

    /// Whether what the bar says of it is still so.
    func isTrue(in tracks: TrackLibrary) -> Bool { kept == nil || partsThere(in: tracks).contains(subject) }

    /// Whether that is over with `other`: made for the same circuit, and of the same.
    func isOver(with other: CircuitChange) -> Bool {
        kept?.change.key == other.key && other.parts.contains(subject)
    }

    /// What of its change can be made again: what it took back itself, and that was given to the circuit by nothing
    /// since. That it is as before is not enough: another step may have chosen the same again.
    func partsToMakeAgain(in tracks: TrackLibrary) -> KeptCircuit.Parts {
        kept?.partsBefore(in: tracks).intersection(takenBack) ?? []
    }

    /// The sessions that go forward from memory with `parts`. Laps by a line that is not made again are not: those
    /// sessions keep what they have, and are read for their sectors. Nor what was only split, without the sectors.
    func sessions(toPutForwardWith parts: KeptCircuit.Parts) -> RetimedSessions {
        // Where nothing could be saved the first time, the sheet's session has laps by the line all the same.
        let isTimedByLine = made.contains(.line) || (made.isEmpty && kept?.change.line != nil)
        if isTimedByLine, !parts.contains(.line) {
            return sessions.leaving(out: sessions.ids.subtracting(sessions.onlySplit))
        }
        return parts.contains(.sectors) || kept?.change.sectors == nil
            ? sessions : sessions.leaving(out: sessions.onlySplit)
    }

    /// Notes that `parts` of its change are made, and what its sessions are to be read for.
    func isMade(_ parts: KeptCircuit.Parts) {
        (made, takenBack) = (parts, [])
        guard kept != nil else { return }
        work = !parts.contains(.line) ? .sectors : parts.contains(.sectors) ? .both : .line
        activity.work = parts == kept?.change.parts ? wording : work
    }
}
