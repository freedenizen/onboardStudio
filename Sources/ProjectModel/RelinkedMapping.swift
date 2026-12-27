import Foundation

/// What becomes of the mapping of a data file that keeps a copy of the Logbook's when it is relinked (#933).
public enum RelinkedMapping: Hashable, Sendable {
    /// It goes on as it was, following or not.
    case unchanged
    /// It follows no more: the file is another, of which the session's car says nothing.
    case stopped
    /// It is the session's file again, whose mapping is the copy it kept: it follows as before.
    case followsAgain
    /// It is the session's file again, but following would change how it is read or shown: that is offered.
    case couldFollow
}

extension Input {
    /// Enters what the file now chosen means for the mapping. The copy is never touched, so nothing is read or
    /// drawn another way, and the session stays: the video's line-up is that of its clips. `inForce` is the
    /// Logbook's mapping of the session, when it can be read.
    ///
    /// Another file is not timed as the session is (#934) either: the setup it has stays, as the video's own.
    public mutating func relinkMapping(
        _ match: FileContents.Match, inForce: AttributeMappingTable?
    ) -> RelinkedMapping {
        if match == .other, dataSettings?.followsLogbookLaps == true {
            changeDataSettings { $0.followsLogbookLaps = false }
        }
        guard let settings = dataSettings, let copy = settings.logbookMapping else { return .unchanged }
        switch match {
        case .other where !settings.mappingDetached:
            changeDataSettings { $0.mappingDetached = true }
            return .stopped
        case .session where settings.mappingDetached:
            guard let inForce, copy.roles(differingFrom: inForce).isEmpty else { return .couldFollow }
            changeDataSettings {
                $0.mappingDetached = false
                $0.logbookMapping = inForce
            }
            return .followsAgain
        case .session, .asBefore, .other: return .unchanged
        }
    }
}
