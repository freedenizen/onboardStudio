import Foundation
import TelemetryKit

/// What times a session's laps in the Logbook, and how they are split and its corners named (#934): the values a
/// data file of a video keeps a copy of when it follows that (`DataInputSettings.followsLogbookLaps`).
public struct SessionLapSetup: Hashable, Sendable {
    /// The line, or for runs the start; `nil` for laps that come with the file.
    public var lapLine: LapLineSpec?
    public var runFinishLine: LapLineSpec?
    /// `nil` where the Logbook does not say: for runs, which it keeps no way of splitting, and for a session whose
    /// timing is noted without them. A file then keeps the sectors it has.
    public var sectors: SectorSpec?
    public var circuitID: String?
    public var configuration: String?
    public var cornerLabels: [String]
    public var turnNames: [TurnName]
    public var turnsSetByHand: Bool
    /// Not taken for runs: their course is laid out at a venue, and is not the circuit.
    public var trackEdges: TrackEdges?

    /// That of `entry`, with `definition` what the track library has for its circuit and configuration. `nil` while
    /// the entry does not say what times its laps: nothing does yet, or an earlier build did not note it. A
    /// video then has nothing to copy, and keeps what it has.
    public init?(of entry: LogbookEntry, definition: TrackDefinition?) {
        guard entry.saysWhatTimesIt else { return nil }
        lapLine = entry.runLines?.start ?? entry.lapTiming?.line
        runFinishLine = entry.runLines?.finish
        // Not noted are not three equal parts: the sector times kept are of another cut, such as a video's own.
        sectors = entry.isRuns ? nil : entry.lapTiming?.sectors
        circuitID = entry.circuitID
        configuration = entry.configuration
        cornerLabels = definition?.cornerLabels ?? []
        turnNames = definition?.turnNames ?? []
        turnsSetByHand = definition?.turnsSetByHand ?? false
        // Sound as they are read from their file. Asked for at every redraw, so not looked through again here.
        trackEdges = definition?.edges
    }

    /// The same, with `definitions` to ask for what is kept under a circuit's key. One that is there and cannot be
    /// read throws, which is not a circuit with none: `nil`, or a video would lose its turns and edges for it.
    public init?(of entry: LogbookEntry, definitions: (String) throws -> TrackDefinition?) {
        do {
            let key = entry.circuitID == nil ? nil : LogbookFilter.circuitKey(of: entry)
            self.init(of: entry, definition: try key.flatMap(definitions))
        } catch {
            return nil
        }
    }
}

extension [LapsRefresh] {
    /// Whether the video is marked edited for them: not for files `added` since it was last saved, which have marked
    /// it already.
    public func marksEdited(added: Set<InputID>) -> Bool { !allSatisfy { added.contains($0.input) } }
}

/// A data file whose copy of its session's laps setup has been replaced (#934), and what of it changed.
public struct LapsRefresh: Hashable, Sendable {
    public enum Part: Hashable, Sendable, CaseIterable {
        /// What times the laps: they may have other numbers and times.
        case laps
        case sectors
        /// The circuit or its configuration.
        case circuit
        case turns
        case edges
    }

    public let input: InputID
    public let parts: Set<Part>
}

extension Input {
    /// Takes `setup` for the file's own, whether or not it follows it.
    public mutating func takeLaps(_ setup: SessionLapSetup) { changeDataSettings { $0.takeLaps(setup) } }
}

extension DataInputSettings {
    /// Whether what times and splits the laps, or the circuit, was set for the file itself.
    public var hasOwnLaps: Bool {
        lapLine != nil || runFinishLine != nil || sectors.cut != SectorSpec() || circuitID != nil
            || configuration != nil || !turnNames.isEmpty || !cornerLabels.isEmpty
    }

    public mutating func takeLaps(_ setup: SessionLapSetup) { _ = take(setup) }

    /// Takes `setup` for the file's own, and returns what that changed.
    mutating func take(_ setup: SessionLapSetup) -> Set<LapsRefresh.Part> {
        let before = self
        var parts: Set<LapsRefresh.Part> = []
        (lapLine, runFinishLine) = (setup.lapLine, setup.runFinishLine)
        if lapLine != before.lapLine || runFinishLine != before.runFinishLine { parts.insert(.laps) }
        // Gates left over from another way of splitting say nothing, and are no change.
        if let split = setup.sectors, split.cut != before.sectors.cut {
            sectors = split
            parts.insert(.sectors)
        }
        (circuitID, configuration) = (setup.circuitID, setup.configuration)
        if circuitID != before.circuitID || configuration != before.configuration { parts.insert(.circuit) }
        (cornerLabels, turnNames, turnsSetByHand) = (setup.cornerLabels, setup.turnNames, setup.turnsSetByHand)
        if cornerLabels != before.cornerLabels || turnNames != before.turnNames
            || turnsSetByHand != before.turnsSetByHand
        {
            parts.insert(.turns)
        }
        // Edges in the same places are the same, whenever and however they were found.
        let isSameRoad =
            switch (before.trackEdges, setup.trackEdges) {
            case (nil, nil): true
            case (let mine?, let kept?): mine.isSamePlaces(as: kept)
            default: false
            }
        if !isSameRoad, setup.runFinishLine == nil {
            trackEdges = setup.trackEdges
            parts.insert(.edges)
        }
        return parts
    }
}

extension Project {
    /// Takes the Logbook's laps, sectors, circuit, turns and edges for every data file that follows them. `setup` is
    /// asked for a session of the Logbook, and gives `nil` for one it does not have or that nothing times:
    /// the file keeps its copy.
    ///
    /// It is no step of Undo, as the line and the gates are the Logbook's, whose own Undo takes them back. A lap the
    /// video names by its number is another lap once `.laps` is among the parts (`carryLaps(of:by:)`).
    ///
    /// `changedHere` are files whose start and finish of runs were changed in the video, and are still to go to the
    /// Logbook.
    public mutating func followLaps(changedHere: Set<InputID> = [], _ setup: (UUID) -> SessionLapSetup?)
        -> [LapsRefresh]
    {
        var changes: [LapsRefresh] = []
        for index in inputs.indices {
            guard var settings = inputs[index].dataSettings, settings.followsLogbookLaps,
                !changedHere.contains(inputs[index].id), let session = settings.logbookEntryID, let now = setup(session)
            else { continue }
            let parts = settings.take(now)
            guard !parts.isEmpty else { continue }
            inputs[index].changeDataSettings { $0 = settings }
            changes.append(LapsRefresh(input: inputs[index].id, parts: parts))
        }
        return changes
    }
}
