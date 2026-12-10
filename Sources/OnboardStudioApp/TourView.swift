import ProjectModel
import SwiftUI

/// One callout of a tour: what it says, and the parts of the window it is about. The first of
/// `subjects` is the one it points at.
struct TourStep {
    let title: String
    let text: String
    let subjects: [TourRegion]
    /// Sits just past the window's leading column — the Logbook's sidebar — at the top of the
    /// middle, when that is in view, rather than in a third of the window (#761).
    var besideLeadingColumn = false
    /// Parts of the window the callout must leave in view though it is not about them: the
    /// Logbook's Getting Started list, which the Sessions card sat on and hid three steps of (#793).
    var keepsClear: Set<TourRegion> = []

    /// Where the callout sits: off everything it talks about (#672), and off what it keeps clear.
    var region: TourRegion { TourPlacement.card(avoiding: Set(subjects).union(keepsClear)) }

    var alignment: Alignment {
        switch region {
        // At the foot of the leading column: the head of the list beside it, and the first rows of
        // the sidebar it sits on, stay in view (#793).
        case .leading: .bottomLeading
        case .center: .center
        case .trailing: .trailing
        }
    }

    /// The arrow beside the title that says where to look, from the callout's third of the window
    /// or, `besideColumn`, from just past the leading column; `nil` with nothing to point at, or
    /// when it is on what it points at.
    func arrow(besideColumn: Bool) -> String? {
        guard let subject = subjects.first else { return nil }
        switch TourPlacement.direction(from: besideColumn ? TourPlacement.besideLeadingColumn : region, to: subject) {
        case -1: return "arrow.left"
        case 1: return "arrow.right"
        default: return nil
        }
    }
}

/// A first-run tour: one callout at a time over a dimmed window, with Next and Skip, and Done
/// alone on the last, where Skip would do the same (#793). Shown once per window kind, and again
/// from Help ▸ Take the Tour — the editor's and the Logbook's (#452).
struct TourCallouts: View {
    let steps: [TourStep]
    @Binding var step: Int?
    /// Where the window's leading column ends, in global coordinates, for a step that sits beside
    /// it; `nil` where no step does.
    var leadingColumnEdge: CGFloat?
    /// Where the tour's own leading edge is, in the same coordinates.
    @State private var start: CGFloat = 0

    var body: some View {
        if let index = step, steps.indices.contains(index) {
            let current = steps[index]
            let inset =
                current.besideLeadingColumn
                ? leadingColumnEdge.flatMap { TourPlacement.inset(besideColumnEndingAt: $0, tourStart: start) } : nil
            let arrow = current.arrow(besideColumn: inset != nil)
            ZStack(alignment: inset == nil ? current.alignment : .topLeading) {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .onTapGesture { advance() }
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(index + 1) of \(steps.count)").font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("tour.step")
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        // Which way to look: the callout is beside what it describes, not on it.
                        if let arrow, arrow == "arrow.left" {
                            Image(systemName: arrow).accessibilityHidden(true)
                        }
                        Text(current.title)
                        if let arrow, arrow == "arrow.right" {
                            Image(systemName: arrow).accessibilityHidden(true)
                        }
                    }
                    .font(.title3.bold())
                    Text(current.text).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        if index + 1 < steps.count {
                            Button("Skip") { step = nil }.accessibilityIdentifier("tour.skip")
                        }
                        Spacer()
                        Button(index + 1 == steps.count ? "Done" : "Next") { advance() }
                            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("tour.next")
                    }
                }
                .padding(20)
                .frame(width: 340)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .shadow(radius: 12)
                // The card as one element, for a test to find where it is (#761).
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("tour.card")
                .padding(
                    inset.map { EdgeInsets(top: 24, leading: $0, bottom: 40, trailing: 40) }
                        ?? EdgeInsets(top: 40, leading: 40, bottom: 40, trailing: 40))
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minX
            } action: {
                start = $0
            }
        }
    }

    func advance() {
        guard let index = step else { return }
        step = index + 1 < steps.count ? index + 1 : nil
    }
}

/// The editor's three steps: one callout each for the sidebar, the preview and the inspector.
struct TourOverlay: View {
    @Bindable var editor: EditorModel

    @AppStorage(Preferences.showGettingStarted.key) private var showGettingStarted = true

    /// The steps, with every card off the Getting Started list while the inspector shows it: the
    /// second sat on it and hid the open step and its buttons (#820).
    static func steps(gettingStartedShowing: Bool) -> [TourStep] {
        let subjects = EditorTour.subjects
        let keepsClear = EditorTour.keepsClear(gettingStartedShowing: gettingStartedShowing)
        return [
            TourStep(
                title: "Inputs and objects",
                text: "The sidebar lists your videos, data files and the gauges drawn on top. Add a video with the "
                    + "toolbar or drop files anywhere in the window.",
                subjects: subjects[0], keepsClear: keepsClear),
            TourStep(
                title: "Preview and timeline",
                text: "The preview is the exact exported frame; drag objects to move them. Below it, the timeline "
                    + "shows each video as a bar you can drag, trim at its edges and zoom (⌘= / ⌘−); segments "
                    + "switch layouts over time.",
                subjects: subjects[1], keepsClear: keepsClear),
            TourStep(
                title: "Inspector",
                text: "Everything about the selected input or object lives here: sync, picture, clips, gauge "
                    + "design. With nothing selected it shows the project settings, Getting Started first.",
                subjects: subjects[2], keepsClear: keepsClear),
        ]
    }

    private var gettingStartedShowing: Bool {
        showGettingStarted && editor.showInspector && editor.inspectsProject
    }

    var body: some View {
        TourCallouts(steps: Self.steps(gettingStartedShowing: gettingStartedShowing), step: $editor.tourStep)
            // A sheet is not part of the tour: files dropped on the window mid-tour brought the
            // import sheet up with a callout left under it (#672).
            .onChange(of: editor.trackDayRequest?.id) { _, request in if request != nil { editor.tourStep = nil } }
    }
}

/// The Logbook's three steps (#452): the app opens there, and its tour used to be the editor's only.
struct LogbookTourOverlay: View {
    @Bindable var model: LogbookModel

    /// The steps for a logbook with sessions in it, or for an empty one, whose middle has no table
    /// yet: the second callout described one that was not there (#672).
    static func steps(isEmpty: Bool) -> [TourStep] {
        [
            TourStep(
                title: "Days, circuits and cars",
                text: "The sidebar narrows the sessions to a track day, a circuit, a car or a year. Begin a day "
                    + "with New Track Day…, or drop a day's files and videos on the window.",
                // The sidebar, and the middle too: its buttons are what this says to press. Beside
                // the sidebar, at the top of the middle, over neither (#761); in the far third, as
                // before, while the sidebar is hidden.
                subjects: [.leading, .center], besideLeadingColumn: true),
            TourStep(
                title: "Sessions",
                text: isEmpty
                    ? "Your sessions are listed here once a day's files are in: one row each, sortable by any "
                        + "column. Trends and Season, above, then show how you are getting on."
                    : "Every session in the logbook, sortable by any column. Select several to correct them at "
                        + "once, and right-click for more. Trends and Season, above, show how you are getting on.",
                // Not on the detail column either, where Getting Started is while no session is
                // chosen: the card hid three of its steps there (#793). At the foot of the
                // sidebar, which the first card has shown. In an empty logbook that foot reaches
                // into the middle's buttons at the window's first size and hid New Track Day…
                // (#806), so the card stays where the first one was, above them: there is no table
                // yet for it to hide.
                subjects: [.center], besideLeadingColumn: isEmpty, keepsClear: [.trailing]),
            TourStep(
                title: "The session",
                text: "The chosen session's laps and conditions, and what to do with it: New Project makes an "
                    + "overlay video, Coach… walks you through the lap. With nothing chosen, Getting Started is "
                    + "here.",
                subjects: [.trailing]),
        ]
    }

    var body: some View {
        TourCallouts(
            steps: Self.steps(isEmpty: model.entries.isEmpty), step: $model.tourStep,
            leadingColumnEdge: model.sidebarEdge
        )
        // A sheet is not part of the tour (#672).
        .onChange(of: model.trackDayRequest?.id) { _, request in if request != nil { model.tourStep = nil } }
        .onChange(of: model.newDayRequested) { _, asked in if asked { model.tourStep = nil } }
    }
}
