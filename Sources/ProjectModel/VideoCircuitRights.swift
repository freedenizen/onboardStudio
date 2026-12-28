import Foundation

/// What a data file of a video may do to its circuit in the track library, and to the line, sectors and turns it has
/// itself (#934). It goes by whose the file's laps are. Asked when a control is shown, and again when it is to write:
/// while a panel or a question was up the file may have begun to follow its session.
public struct VideoCircuitRights: Hashable, Sendable {
    /// Whose the laps of a data file are.
    public enum Laps: Hashable, Sendable, CaseIterable {
        /// The video's own: it does not follow a session, or that is not in the Logbook any more.
        case own
        /// Its session's, which nothing times yet: until then they are what the video finds.
        case untimedSession
        case session
    }

    public var laps: Laps
    /// The file is at a circuit the app knows.
    public var knowsCircuit: Bool

    public init(laps: Laps, knowsCircuit: Bool) { (self.laps, self.knowsCircuit) = (laps, knowsCircuit) }

    /// `session` is the one the file has in the Logbook; `nil` where it has none there.
    public init(of settings: DataInputSettings, session: LogbookEntry?, knowsCircuit: Bool) {
        let session = settings.followsLogbookLaps ? session : nil
        self.init(
            laps: session.map { $0.saysWhatTimesIt ? .session : .untimedSession } ?? .own, knowsCircuit: knowsCircuit)
    }

    /// The line, the sectors, the circuit and the names are set in the video.
    public var canSetHere: Bool { laps != .session }
    /// What is set here can be kept for the circuit. For a session nothing times too: what was set in its video would
    /// else be lost once something does.
    public var canSave: Bool { canSetHere && knowsCircuit }
    /// The circuit's card has it, for a file that is to follow the circuit.
    public var canReset: Bool { laps == .own && knowsCircuit }
    public var importing: Importing? {
        switch laps {
        case .own: .circuitToo
        case .untimedSession: knowsCircuit ? nil : .videoOnly
        case .session: nil
        }
    }

    /// What changes the circuit from a video.
    public enum Action: Hashable, Sendable, CaseIterable { case save, reset, importFile }

    public func allows(_ action: Action) -> Bool {
        switch action {
        case .save: canSave
        case .reset: canReset
        case .importFile: importing == .circuitToo
        }
    }

    /// Whom a definition file imported in the video is for.
    public enum Importing: Hashable, Sendable { case circuitToo, videoOnly }
}
