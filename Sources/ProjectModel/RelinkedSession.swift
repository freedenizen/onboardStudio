import Foundation

/// Whose session a file chosen with Relink… is, in the Logbook (#993). Until it was asked, the data input went on as
/// the session it was entered as whatever the new file was, and a file from another drive read from that session and
/// wrote to it.
public enum RelinkedSession: Hashable, Sendable {
    /// The session's own file, the file it was, or another export of the same drive.
    case same(FileContents.Match)
    /// The very file of another session in the Logbook.
    case another(UUID)
    /// Another export of the drive of another session there. Its columns may have other names, and its laps may be
    /// other laps, so what the Logbook has of them is not for it (#465).
    case anotherAsExport(UUID)
    /// The file of another logger of this session (#841), which is no session of its own.
    case otherLogger(of: UUID)
    /// A drive that is not its session's, and that the Logbook does not have.
    case none
    /// Nothing shows whose it is: it cannot be read, or there is nothing to compare it with. As with `none`, no session
    /// is its, so that nothing of it is written to one.
    case unknown

    /// The session it goes with now, where that is another than before.
    public var sessionID: UUID? {
        switch self {
        case .another(let id), .anotherAsExport(let id), .otherLogger(let id): id
        case .same, .none, .unknown: nil
        }
    }

    /// What the file is to the mapping, the laps and the processing that the video has from the Logbook.
    public var match: FileContents.Match {
        switch self {
        case .same(let match): match
        case .another: .session
        case .anotherAsExport, .otherLogger, .none, .unknown: .other
        }
    }
}

extension DataInputSettings {
    /// The file stands in for a session's and was not found to be that drive, nor one the Logbook had: no session is
    /// its.
    public var hasLeftItsSession: Bool { mappingDetached && settingsSessionID == nil }

    /// The file is known to be another than the Logbook's of its session.
    public var isRelinkedToAnother: Bool { mappingDetached || processingDetached }
}

extension Input {
    /// Enters which session the file now chosen is. Where the data lies in the video is left as it is.
    ///
    /// Of another session it takes what it took of the one before: `isTimed` says whether that one says what times it,
    /// without which the laps it has stay, as the video's own.
    public mutating func relinkSession(_ session: RelinkedSession, isTimed: Bool) {
        switch session {
        case .same: break
        case .another(let id):
            changeDataSettings {
                ($0.logbookEntryID, $0.joinedLogbookEntryID) = (id, nil)
                // With no copy there is nothing to follow again, and nothing that was let go of.
                if $0.logbookMapping == nil { $0.mappingDetached = false }
                if !isTimed { $0.followsLogbookLaps = false }
            }
        case .anotherAsExport(let id):
            changeDataSettings { ($0.logbookEntryID, $0.joinedLogbookEntryID) = (id, nil) }
        case .otherLogger(let id):
            changeDataSettings { ($0.logbookEntryID, $0.joinedLogbookEntryID) = (nil, id) }
        case .none, .unknown:
            changeDataSettings { ($0.logbookEntryID, $0.joinedLogbookEntryID, $0.mappingDetached) = (nil, nil, true) }
        }
    }
}

/// What a video says of it.
public enum RelinkedSessionWording {
    /// After Relink…; `nil` while the file is its session's as before. `title` is that of the session it goes with.
    public static func relinked(_ file: String, _ session: RelinkedSession, title: String?) -> String? {
        let name = title.map { ": \($0)" } ?? ""
        return switch session {
        case .same: nil
        case .another, .anotherAsExport:
            "“\(file)” now goes with a session in the Logbook\(name)."
        case .otherLogger: "“\(file)” is now the file of another logger of a session in the Logbook\(name)."
        case .none:
            "“\(file)” is another drive now, which the Logbook does not have. It goes with no session in the Logbook."
        case .unknown:
            "Nothing shows that “\(file)” is the drive that was here. It goes with no session in the Logbook."
        }
    }

    /// Under the file's name from then on.
    public static let noSession =
        "Since it was relinked, this file goes with no session in the Logbook: nothing shows that it is the drive that "
        + "was here. To keep its drive there, choose File ▸ Add Files to Logbook…."
}
