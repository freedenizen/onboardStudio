import Foundation
import TelemetryKit

/// What the Coaching window reads (#321): which data input, which lap, against what.
///
/// Saved in the project so the window shows the same analysis when the project is reopened, and
/// so changing the reference is an undoable edit. The analysis itself is never saved: it is
/// derived from the data every time.
public struct CoachingSettings: Hashable, Codable, Sendable {
    /// What the lap is compared with.
    public enum Reference: Hashable, Codable, Sendable {
        /// The session's quickest complete lap.
        case sessionBest
        /// A particular lap of the same data input.
        case lap(Int)
        /// The quickest lap-length stretch of the session, starting anywhere.
        case fastestRolling
        /// The best sector of each lap joined into one.
        case compositeOptimal
        /// A lap of another data input: another session, or another driver.
        case otherInput(dataInputID: InputID, lap: Int)
        /// A session in the logbook at the same circuit (#352): its `lap`, else its best lap;
        /// read in on demand, matched by position as another file's lap is.
        case logbook(entryID: UUID, lap: Int?)
    }

    /// The data input the lap comes from.
    public var dataInputID: InputID
    /// The lap to read; `nil` follows the playhead.
    public var lap: Int?
    public var reference: Reference
    /// Line the two laps up by place rather than metre for metre (#333): for two laps of one
    /// session driven on deliberately different lines, where distance into the lap drifts
    /// through the corner. Off is how every reading was made before it existed.
    public var alignByPosition: Bool
    /// Stretches of `dataInputID`'s session the driver marked as held up by traffic or a flag
    /// (#571), in the data file's own time. The coaching leaves the corners they cover out of the
    /// opportunities and the consistency figures. Absent before #571; no marks reads every corner,
    /// as every reading did then. A video reads its own only for a data file with no session in the Logbook, or
    /// one it had before #937 (`Project.marksSession(of:)`).
    public var traffic: [TrafficSpan]
    /// Stretches of the same session where the driver said a traffic suggestion was wrong (#572):
    /// the window does not offer a suggestion they cover again. Absent before #572; suggestions
    /// change nothing in a reading, so none dismissed reads as every reading did then.
    public var dismissedTraffic: [LapProfile.Window]
    /// Laps of the same session the driver said do not count (#554), for a data input with no
    /// Logbook entry: one that has an entry keeps them on the entry, so the Logbook and the
    /// project read the same marks. Only the Coaching window reads them; a project never renders
    /// with them. Absent before #554, as none: every lap counted.
    public var lapMarks: [LapMark]

    public init(
        dataInputID: InputID, lap: Int? = nil, reference: Reference = .sessionBest, alignByPosition: Bool = false,
        traffic: [TrafficSpan] = [], dismissedTraffic: [LapProfile.Window] = [], lapMarks: [LapMark] = []
    ) {
        self.dataInputID = dataInputID
        self.lap = lap
        self.reference = reference
        self.alignByPosition = alignByPosition
        self.traffic = traffic
        self.dismissedTraffic = dismissedTraffic
        self.lapMarks = lapMarks
    }

    /// Whether a driver marked anything on the session here, besides choosing what to compare.
    public var hasMarks: Bool { !traffic.isEmpty || !dismissedTraffic.isEmpty || !lapMarks.isEmpty }

    /// What a video made from the session these are kept on begins with (#937): the lap and what it is compared with,
    /// for its data file `input`, which has the Logbook's laps and so their numbers. The marks stay with the session.
    public func beginning(videoOf input: InputID) -> CoachingSettings {
        var reference = reference
        // A lap of another file of some video, which this one has not.
        if case .otherInput = reference { reference = .sessionBest }
        return CoachingSettings(
            dataInputID: input, lap: lap, reference: reference, alignByPosition: alignByPosition)
    }

    /// The marks that apply to `input`'s session: none for an input the settings do not name.
    public func traffic(for input: InputID) -> [TrafficSpan] { input == dataInputID ? traffic : [] }

    /// The laps of `input`'s session that do not count, as the settings keep them.
    public func lapMarks(for input: InputID) -> [LapMark] { input == dataInputID ? lapMarks : [] }

    /// The dismissed suggestions that apply to `input`'s session.
    public func dismissedTraffic(for input: InputID) -> [LapProfile.Window] {
        input == dataInputID ? dismissedTraffic : []
    }

    private enum CodingKeys: String, CodingKey {
        case dataInputID, lap, reference, alignByPosition, traffic, dismissedTraffic, lapMarks
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dataInputID = try c.decode(InputID.self, forKey: .dataInputID)
        lap = try c.decodeIfPresent(Int.self, forKey: .lap)
        reference = try c.decodeIfPresent(Reference.self, forKey: .reference) ?? .sessionBest
        alignByPosition = try c.decodeIfPresent(Bool.self, forKey: .alignByPosition) ?? false
        traffic = try c.decodeIfPresent([TrafficSpan].self, forKey: .traffic) ?? []
        dismissedTraffic = try c.decodeIfPresent([LapProfile.Window].self, forKey: .dismissedTraffic) ?? []
        lapMarks = try c.decodeIfPresent([LapMark].self, forKey: .lapMarks) ?? []
    }
}

extension Project {
    /// Has a video of the session `entry` begin with what the session is compared with (#937), and its own from then on.
    /// Only for a file just added, the video's first data, once it has the session's laps, whose numbers the choices go
    /// by; what is chosen already stays.
    public mutating func beginComparison(of input: InputID, from entry: LogbookEntry) {
        guard coaching == nil, dataInputs.first?.id == input, let kept = entry.coaching else { return }
        coaching = kept.beginning(videoOf: input)
    }
}

extension Project {
    /// The Logbook's session whose traffic marks the data file `input` is read with (#937); `nil` for one read with
    /// the project's own: a file that is no session's, or that was in the video before, or was relinked to another.
    public func marksSession(of input: InputID) -> UUID? {
        guard let settings = self.input(input)?.dataSettings, !settings.legacyOwnTraffic, !settings.mappingDetached
        else { return nil }
        return settings.logbookEntryID
    }

    /// The marks `input` is read with, `entry` being the Logbook's answer for its session. One the Logbook does not
    /// have leaves the project's own.
    public func traffic(for input: InputID, entry: (UUID) -> LogbookEntry?) -> [TrafficSpan] {
        guard let session = marksSession(of: input), let entry = entry(session) else {
            return coaching?.traffic(for: input) ?? []
        }
        return entry.coaching?.traffic(for: InputID(session)) ?? []
    }
}
