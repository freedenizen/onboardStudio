import Foundation
import ProjectModel

// MARK: - Following how a session's data is worked on (#935)

extension EditorModel {
    /// How the data of a session is worked on in the Logbook; `nil` while the cars cannot be read.
    func processingInForce(for entry: LogbookEntry) -> DataProcessing? {
        LogbookGlance.shared.mappings?.processing(for: entry)
    }

    /// The same for a data file that follows its session; `nil` for one that does not, or whose session is not here.
    func processingInForce(for input: Input) -> DataProcessing? {
        guard let settings = input.dataSettings, settings.takesLogbookProcessing else { return nil }
        return settings.logbookEntryID.flatMap(logbookEntry).flatMap(processingInForce(for:))
    }

    /// Whose settings a data file has, for its inspector.
    func processingSource(_ settings: DataInputSettings) -> ProcessingSource {
        ProcessingSource(settings, isInLogbook: settings.logbookEntryID.flatMap(logbookEntry) != nil)
    }

    /// What the inspector's pop-up offers of a data file; empty for one that has no session to follow.
    func processingChoices(of input: Input) -> [ProcessingSource] {
        guard let settings = input.dataSettings else { return [] }
        return processingSource(settings).choices(canFollow: mapping.sessionFiles[input.id] != nil)
    }

    /// Has a data file worked on as its session is in the Logbook, or as this video says: one step of Undo.
    func chooseProcessing(_ source: ProcessingSource, for id: InputID) {
        guard let input = project.input(id), let settings = input.dataSettings, processingSource(settings) != source
        else { return }
        switch source {
        case .logbook:
            guard let entry = settings.logbookEntryID.flatMap(logbookEntry), let now = processingInForce(for: entry)
            else {
                statusMessage = ProcessingWording.unreadable
                return
            }
            edit("Use the Logbook’s Processing") { $0.useLogbookProcessing(id, copy: now) }
            statusMessage = ProcessingWording.follows(input.label, session: Self.sessionTitle(entry))
        case .own:
            edit("Use This Video’s Own Processing") { $0.useOwnProcessing(id) }
            statusMessage = ProcessingWording.isOwn(input.label, settings)
        case .kept: return
        }
    }
}
