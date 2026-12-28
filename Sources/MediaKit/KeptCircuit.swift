import Foundation
import ProjectModel
import TelemetryKit

/// What a step changed in the track library: the line, with the turns pinned for it, the sectors, and what an imported
/// file had of turns and edges. Each is put back,
/// or made again, only where it is still as the step left it: one changed since is another's.
struct KeptCircuit {
    let change: CircuitChange
    /// The definitions it changed as they were.
    private let earlier: [String: TrackDefinition]
    /// Who the circuit's was owed to once the change was last made. A shipped definition's own credit may be in it by
    /// then, which neither the change nor what was there before has.
    private var creditLeft: String?

    /// Parts of a circuit's definition, those of a change or some of them.
    struct Parts: OptionSet {
        let rawValue: Int
        static let line = Parts(rawValue: 1)
        static let sectors = Parts(rawValue: 2)
        static let turns = Parts(rawValue: 4)
        static let edges = Parts(rawValue: 8)

        /// "line and sectors".
        var words: String {
            let names = [(Parts.line, "line"), (.sectors, "sectors"), (.turns, "turns"), (.edges, "edges")]
            return names.filter { contains($0.0) }.map(\.1).formatted(
                .list(type: .and).locale(Locale(identifier: "en_GB")))
        }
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
        let now = tracks.definition(id: change.key)
        var parts: Parts = []
        if let line = change.line, now?.startFinish?.isSameLine(as: line) == true { parts.insert(.line) }
        if change.removesLine, now?.startFinish == nil { parts.insert(.line) }
        // Three equal parts that were chosen are not those of a circuit that has none.
        if let given = change.sectors, sectors(in: tracks) == given.cut,
            now?.hasChosenSectors ?? false != change.removesSectors
        {
            parts.insert(.sectors)
        }
        if change.changesTurns, let imported = change.imported, now?.hasSameTurns(as: imported) == true {
            parts.insert(.turns)
        }
        if change.changesEdges, Self.areSame(now?.edges, change.imported?.edges) { parts.insert(.edges) }
        return parts
    }

    /// Those that the circuit has as they were before the change, and none given to it since.
    func partsBefore(in tracks: TrackLibrary) -> Parts {
        var parts: Parts = []
        let (now, before) = (tracks.definition(id: change.key), earlier[change.key])
        let isBefore = now?.startFinish.map { now in lineBefore.map(now.isSameLine) == true } ?? (lineBefore == nil)
        if change.changesLine, isBefore { parts.insert(.line) }
        if change.sectors != nil, sectors(in: tracks) == sectorsBefore,
            now?.hasChosenSectors ?? false == before?.hasChosenSectors ?? false
        {
            parts.insert(.sectors)
        }
        if change.changesTurns, (now?.turnNames ?? []) == (before?.turnNames ?? []),
            (now?.cornerLabels ?? []) == (before?.cornerLabels ?? []),
            (now?.turnsSetByHand ?? false) == (before?.turnsSetByHand ?? false)
        {
            parts.insert(.turns)
        }
        if change.changesEdges, Self.areSame(now?.edges, before?.edges) { parts.insert(.edges) }
        return parts
    }

    private static func areSame(_ one: TrackEdges?, _ other: TrackEdges?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return one.isSamePlaces(as: other)
    }

    /// Gives the circuit `parts` of the change and pins the turns, all or nothing. A definition that is there and cannot
    /// be read is not one that is not there: it is not written over, as a plan and turns may be in it.
    mutating func make(_ parts: Parts, in tracks: TrackLibrary) throws {
        for key in change.keys { _ = try tracks.definitionIfReadable(id: key) }
        try tracks.whole(change.keys) {
            // Before the line, so that nothing counts them from it meanwhile.
            if parts.contains(.line) {
                for pins in change.pinned { try tracks.pinTurns(pins.turns, id: pins.key) { pins.fresh } }
            }
            try tracks.setTiming(
                line: parts.contains(.line)
                    ? change.isLineWhole ? change.line : change.line?.forCircuit(inPlaceOf: lineBefore) : nil,
                sectors: parts.contains(.sectors) ? change.sectors : nil,
                removingSectors: parts.contains(.sectors) && change.removesSectors, id: change.key
            ) { change.fresh }
            if parts.contains(.line), change.removesLine {
                try tracks.restoreTiming(of: nil, id: change.key, sectors: false)
            }
            if let imported = change.imported {
                try tracks.take(
                    imported, turns: parts.contains(.turns), edges: parts.contains(.edges), id: change.key
                ) { change.fresh }
            }
            if !parts.isEmpty { try tracks.addCredit(change.credit, id: change.key) }
            // With no definition and none to begin, nothing was written: the others would be read for a line not there.
            guard partsThere(in: tracks).isSuperset(of: parts) else { throw CocoaError(.fileWriteUnknown) }
        }
        creditLeft = tracks.definition(id: change.key)?.credit
    }

    /// Puts `parts` back, the turns with the line, all or nothing. Turns named since stay.
    func takeBack(_ parts: Parts, in tracks: TrackLibrary) throws {
        guard !parts.isEmpty else { return }
        try tracks.whole(change.keys) {
            try tracks.restoreTiming(
                of: earlier[change.key], id: change.key, line: parts.contains(.line), sectors: parts.contains(.sectors))
            if let imported = change.imported {
                try tracks.giveBack(
                    imported, to: earlier[change.key], turns: parts.contains(.turns), edges: parts.contains(.edges),
                    id: change.key)
            }
            try tracks.takeBackCredit(creditLeft, to: earlier[change.key], id: change.key)
            guard parts.contains(.line) else { return }
            for pins in change.pinned where tracks.definition(id: pins.key)?.turnNames == pins.turns {
                try tracks.restoreTurns(of: earlier[pins.key], id: pins.key)
            }
        }
    }

    /// "The circuit's line has been placed elsewhere since", for `parts` that can no longer be put back or made again.
    static func changedSince(_ parts: Parts) -> String {
        if parts.contains(.line) { return "The circuit's line has been placed elsewhere since" }
        if parts.contains(.sectors) { return "The circuit's sectors have been changed since" }
        return "The circuit's \(parts == .turns ? "turns" : parts == .edges ? "edges" : "turns or edges") have been "
            + "changed since"
    }

    /// Why `parts` were not made again, and what was.
    static func words(notRedone parts: Parts, redone: Parts) -> String {
        guard !redone.isEmpty else { return "\(changedSince(parts)), so nothing was redone." }
        return "\(changedSince(parts)), so only the \(redone.words) \(redone == .line ? "was" : "were") redone."
    }
}

extension CircuitChange {
    /// What it changes.
    var parts: KeptCircuit.Parts {
        var parts: KeptCircuit.Parts = []
        if changesLine { parts.insert(.line) }
        if sectors != nil { parts.insert(.sectors) }
        if changesTurns { parts.insert(.turns) }
        if changesEdges { parts.insert(.edges) }
        return parts
    }

    /// What it changes of the circuit, for what could not be written.
    var what: String { parts.words }
}

extension CircuitTimingStep {
    /// What the circuit has of what this step gave it, when it was last made; nothing given to it since.
    func partsThere(in tracks: TrackLibrary) -> KeptCircuit.Parts {
        kept?.partsThere(in: tracks).intersection(made) ?? []
    }

    /// What the bar's words of it are about: the line, where that was changed, else the sectors, else all there is.
    private var subject: KeptCircuit.Parts {
        made.contains(.line) ? .line : made.contains(.sectors) ? .sectors : made
    }

    /// Whether what the bar says of it is still so.
    func isTrue(in tracks: TrackLibrary) -> Bool { kept == nil || !partsThere(in: tracks).isDisjoint(with: subject) }

    /// Whether that is over with `other`: made for the same circuit, and of the same.
    func isOver(with other: CircuitChange) -> Bool {
        kept?.change.key == other.key && !other.parts.isDisjoint(with: subject)
    }

    /// What of its change can be made again: what it took back itself, and that was given to the circuit by nothing
    /// since. That it is as before is not enough: another step may have chosen the same again.
    func partsToMakeAgain(in tracks: TrackLibrary) -> KeptCircuit.Parts {
        kept?.partsBefore(in: tracks).intersection(takenBack) ?? []
    }

    /// The sessions that go forward from memory with `parts`. Laps by a line that is not made again are not: those
    /// sessions keep what they have, and are read for their sectors. Nor what was only split, without the sectors.
    func sessions(toPutForwardWith parts: KeptCircuit.Parts) -> RetimedSessions {
        // Nor any with the turns or the edges alone.
        if parts.isDisjoint(with: [.line, .sectors]) { return RetimedSessions() }
        // Where nothing could be saved the first time, the sheet's session has laps by the line all the same.
        let isTimedByLine = made.contains(.line) || (made.isEmpty && kept?.change.changesLine == true)
        if isTimedByLine, !parts.contains(.line) {
            return sessions.leaving(out: sessions.ids.subtracting(sessions.onlySplit))
        }
        return parts.contains(.sectors) || kept?.change.sectors == nil
            ? sessions : sessions.leaving(out: sessions.onlySplit)
    }

    /// The sessions to be read now that it is made: none for its turns and its edges alone.
    var unreadSessions: [UUID] {
        guard kept == nil || !made.isDisjoint(with: [.line, .sectors]) else { return [] }
        return due.filter { !sessions.ids.contains($0) }
    }

    /// Notes that `parts` of its change are made, and what its sessions are to be read for.
    func isMade(_ parts: KeptCircuit.Parts) {
        (made, takenBack) = (parts, [])
        guard kept != nil else { return }
        work = !parts.contains(.line) ? .sectors : parts.contains(.sectors) ? .both : .line
        activity.work = parts == kept?.change.parts ? wording : work
    }
}
