import ProjectModel
import SwiftUI

// MARK: - The Processing view (#935)

extension AttributeMappingWindow {
    @ViewBuilder
    func processing(_ place: AttributeWindowPlace, _ mappings: LogbookMappings) -> some View {
        if let level = place.scope, !level.isVideos {
            let drawn = drawn(place)
            let chain = mappings.processingChain(
                editing: level, session: subjectSession(of: place)?.ownProcessing ?? DataProcessing(),
                car: place.subject?.car ?? "")
            ProcessingView(
                chain: chain, level: level, hasSubject: place.subject != nil,
                explanation: Self.explanation(ofProcessingAt: level), sample: fieldSample(place),
                write: { write(chain.own, $0, in: drawn) }
            )
            // Another level is another view: no field being typed for the last one is left open over it.
            .id(drawn)
        } else {
            ProcessingIsVideos()
        }
    }

    private static func explanation(ofProcessingAt level: AttributeMappingScope) -> String {
        let reach =
            switch level {
            case .car: "Every session in this car is read this way, unless a session sets its own."
            case .session: "This session only, when it is the exception."
            case .global, .project, .input:
                "Every session has these fields, beside those of its car and any of its own."
            }
        return reach + " Videos are not changed: each has its own settings, in its data file’s inspector."
    }

    /// The file whose channels an expression can name: the one the window reads for the mapping too.
    private func fieldSample(_ place: AttributeWindowPlace) -> CalculatedFieldSample {
        readsVideo(place)
            ? CalculatedFieldSample(name: videoInput(place)?.label ?? "", session: videoSession(place))
            : CalculatedFieldSample(name: sample.entry?.nameAndTime ?? "", session: sample.session)
    }

    /// Writes what the driver made of `old` at the level it was drawn for, as one step of the mappings' Undo;
    /// nowhere when the window is on another by now.
    private func write(_ old: DataProcessing, _ new: DataProcessing, in drawn: DrawnLevel) {
        guard case .logbook(let place)? = drawn.target(now: self.drawn(self.place)) else { return }
        model.changeMappings([LogbookMappingEdit(at: place, from: old, to: new)])
    }
}
