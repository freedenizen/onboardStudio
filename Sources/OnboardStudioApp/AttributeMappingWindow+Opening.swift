import ProjectModel
import SwiftUI

extension AttributeMappingWindow {
    static let windowID = "attributes"

    /// Opens the window on a session of the Logbook: on its car's mapping, since a logger's wiring
    /// belongs to the car, and on its own when it names none (#932).
    static func open(_ openWindow: OpenWindowAction, entry: LogbookEntry, tab: Tab = .attributes) {
        let subject = AttributeSubject(entry)
        open(openWindow, subject: subject, scope: subject.openingScope, tab: tab)
    }

    static func open(_ openWindow: OpenWindowAction, car: String) {
        open(openWindow, subject: .car(car), scope: .car)
    }

    /// Opens the window from a video (#933), on `input` or on the file the user was looking at when they
    /// asked: for one that follows the Logbook, on its session there, and for any other on the file itself.
    static func open(
        _ openWindow: OpenWindowAction, for editor: EditorModel?, input: InputID? = nil, tab: Tab = .attributes,
        focusesWaiting: Bool = false
    ) {
        let place = editor?.placeToMap(input, forWaiting: focusesWaiting)
        open(openWindow, subject: place?.subject, scope: place?.scope, tab: tab, focusesWaiting: focusesWaiting)
    }

    /// Opens the window on `scope` and `tab`. With no `subject` the window stays on the session or the car
    /// it was last opened on.
    static func open(
        _ openWindow: OpenWindowAction, subject: AttributeSubject? = nil, scope: AttributeMappingScope? = nil,
        tab: Tab = .attributes,
        focusesWaiting: Bool = false
    ) {
        AttributeWindowRouter.shared.request = AttributeWindowRouter.Request(
            subject: subject, scope: scope, tab: tab, focusesWaiting: focusesWaiting)
        openWindow(id: windowID)
    }
}

extension EditorModel {
    /// Where the attributes of `input` are mapped; with none given, of the data file selected, else of the
    /// video. `forWaiting`: what is asked for is where the attributes the gauges wait for are mapped.
    func placeToMap(
        _ input: InputID?, forWaiting: Bool
    ) -> (subject: AttributeSubject?, scope: AttributeMappingScope) {
        let levels = mappingLevels
        let data = project.dataInputs.map(\.id)
        let selected = input ?? selectedInput.flatMap { $0.kind.isData ? $0.id : nil }
        var chosen = selected
        if forWaiting, chosen.map({ channelsWaitingForData(input: $0).isEmpty }) ?? true {
            let waiting = data.first { !channelsWaitingForData(input: $0).isEmpty }
            // Files mapped in the video are all reached from its own level.
            if let waiting, selected != nil || levels.followers[waiting] != nil { chosen = waiting }
        }
        if chosen == nil, levels.files.isEmpty { chosen = data.first }
        if let chosen {
            guard let entry = mappingSession(of: chosen) else { return (nil, .input(chosen)) }
            let subject = AttributeSubject(entry)
            return (subject, subject.openingScope)
        }
        if levels.hasVideoLevel { return (nil, .project) }
        return (nil, levels.files.first.map(AttributeMappingScope.input) ?? .global)
    }
}
