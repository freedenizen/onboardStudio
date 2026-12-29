import ProjectModel
import SwiftUI

/// Which text field of the attribute table has keyboard focus, so the window can put it
/// somewhere useful: on the first row when it opens, and on the first match when Return is
/// pressed in the filter (#200).
enum AttributeFocus: Hashable {
    case source(String)
    case threshold(String)
}

/// What the attribute window was last asked to show, by a menu command or an inspector button.
///
/// The window is a single `Window` scene, so `openWindow` cannot carry a value to it; this is the
/// value, handed over the way `ActiveEditor` hands over the editor.
@MainActor @Observable final class AttributeWindowRouter {
    static let shared = AttributeWindowRouter()

    struct Request: Equatable {
        var subject: AttributeSubject?
        var scope: AttributeMappingScope?
        var tab: AttributeMappingWindow.Tab
        /// Whether the keyboard goes to the first attribute that gauges wait for: what the next
        /// step's Map Attributes… sent the user to map (#755).
        var focusesWaiting = false
        /// Two identical requests in a row are still two requests: the second must reapply what
        /// the user changed in between.
        let id = UUID()
    }

    var request: Request?

    private init() {}
}

/// A button that opens the window, for the places that used to hold the table itself.
struct OpenAttributeWindowButton: View {
    let title: String
    /// Distinct per place, because more than one of these can share an inspector and a query for
    /// "the button that opens the window" would then match several.
    let identifier: String
    let scope: AttributeMappingScope?
    let tab: AttributeMappingWindow.Tab
    let focusesWaiting: Bool
    /// A session of the Logbook, to open on its car's mapping or its own instead of `scope`.
    var entry: LogbookEntry?
    /// A video, to open where the attributes of `input` are mapped, or of the file selected in it (#933).
    var video: EditorModel?
    var input: InputID?
    @Environment(\.openWindow) private var openWindow

    init(
        _ title: String = "Map Attributes…", identifier: String = "attributes.open",
        scope: AttributeMappingScope? = nil, tab: AttributeMappingWindow.Tab = .attributes,
        focusesWaiting: Bool = false, entry: LogbookEntry? = nil,
        video: EditorModel? = nil, input: InputID? = nil
    ) {
        self.entry = entry
        self.video = video
        self.input = input
        self.title = title
        self.identifier = identifier
        self.scope = scope
        self.tab = tab
        self.focusesWaiting = focusesWaiting
    }

    var body: some View {
        Button(title) {
            if let entry {
                AttributeMappingWindow.open(openWindow, entry: entry, tab: tab)
            } else if let video {
                AttributeMappingWindow.open(
                    openWindow, for: video, input: input, tab: tab, focusesWaiting: focusesWaiting)
            } else {
                AttributeMappingWindow.open(openWindow, scope: scope, tab: tab, focusesWaiting: focusesWaiting)
            }
        }
        .accessibilityIdentifier(identifier)
    }
}

/// Puts keyboard focus in the attribute window's filter field, for ⌘F.
struct FocusFilterAction {
    let perform: () -> Void
    func callAsFunction() { perform() }
}

extension FocusedValues {
    /// The attribute window's view, while it is the key window: for View ▸ Attributes (⌘1), Import Report (⌘2)
    /// and Processing (⌘3).
    @Entry var attributeTab: Binding<AttributeMappingWindow.Tab>?
    /// The attribute window's *Show every attribute* or *Show every column*, whichever its view has.
    @Entry var attributeShowAll: Binding<Bool>?
    /// Focuses the attribute window's filter field.
    @Entry var attributeFilterFocus: FocusFilterAction?
}
