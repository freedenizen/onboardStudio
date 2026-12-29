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
                explanation: Self.explanation(ofProcessingAt: level), file: fieldFile(place),
                editing: fieldInSheet(place),
                write: { write(chain.own, $0, in: drawn) }
            )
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
    private func fieldFile(_ place: AttributeWindowPlace) -> CalculatedFieldFile? {
        if readsVideo(place) {
            return videoSession(place).map { CalculatedFieldFile(name: videoInput(place)?.label ?? "", session: $0) }
        }
        return sample.session.map { CalculatedFieldFile(name: sample.entry?.nameAndTime ?? "", session: $0) }
    }

    /// What a field in the sheet is typed for. The same when the window is sent to the same level again, or its
    /// car is renamed, which leave the sheet as it is. A session given another car has no *This Car* to be on until
    /// that is chosen again (`AttributeWindowPlace`), so the scope says that.
    func fieldLevel(_ place: AttributeWindowPlace) -> CalculatedFieldLevel {
        CalculatedFieldLevel(turn: model.attributeSubject.turn, scope: place.scope)
    }

    /// The field in the sheet, while the window is on the level it is typed for.
    func fieldInSheet(_ place: AttributeWindowPlace) -> Binding<CalculatedFieldEdit?> {
        let level = fieldLevel(place)
        return Binding(
            get: { editingField?.level == level ? editingField?.edit : nil },
            set: { editingField = $0.map { (level, $0) } })
    }

    /// Whether `request` is for the level on show, with a field in the sheet: then there is nothing to go to, and
    /// going to another view would throw away what is typed.
    func leavesSheetAlone(_ request: AttributeWindowRouter.Request) -> Bool {
        let place = place
        guard fieldInSheet(place).wrappedValue != nil else { return false }
        var followed = model.attributeSubject
        if let subject = request.subject { followed.choose(subject) }
        return followed.turn == model.attributeSubject.turn && (request.scope ?? place.scope) == place.scope
    }

    /// Writes what the driver made of `old` at the level it was drawn for, as one step of the mappings' Undo;
    /// nowhere when the window is on another by now.
    private func write(_ old: DataProcessing, _ new: DataProcessing, in drawn: DrawnLevel) {
        guard case .logbook(let place)? = drawn.target(now: self.drawn(self.place)) else { return }
        model.changeMappings([LogbookMappingEdit(at: place, from: old, to: new)])
    }
}

/// A level as the window has it: which car or session it was sent to, and which of the levels.
struct CalculatedFieldLevel: Equatable {
    var turn: Int
    var scope: AttributeMappingScope?
}
