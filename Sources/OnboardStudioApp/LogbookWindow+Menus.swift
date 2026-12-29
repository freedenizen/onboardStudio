import AppKit
import ProjectModel
import SwiftUI

/// The Logbook's toolbar, and what it hands the menu bar while it is in front (#450).
extension LogbookWindow {
    /// The session on show and the window's actions, for `LogbookCommands`: the same closures the
    /// detail's buttons and the toolbar call, so a menu item and its button cannot drift apart.
    var commandContext: LogbookCommandContext {
        let entry = shownEntry
        return LogbookCommandContext(
            session: entry, selected: selectedEntries, days: model.days, view: $view,
            sessionsHaveFocus: sessionsFocused, hasProject: active.editor != nil,
            hasClips: entry.map { !model.clips(of: $0).isEmpty } ?? false,
            comparisons: entry.map { comparisons(for: $0) } ?? [],
            startFinish: { model.startFinish = StartFinishRequest(entry: $0) },
            nameTurns: nameTurnsOnShow, trackEdges: trackEdgesOnShow,
            newProject: { newProject(fromSession: $0, template: $1) },
            addToProject: { addToCurrentProject($0) },
            coach: { coach($0) },
            replay: { ReplayWindow.open(openWindow, entry: $0) },
            analyse: { AnalysisWindow.open(openWindow, entry: $0) },
            lineUp: { model.lineUp($0) },
            mapAttributes: { AttributeMappingWindow.open(openWindow, entry: $0) },
            addLogger: { addLogger(to: $0) }, undo: undoManager,
            exportTelemetry: { exportingTelemetry = $0 },
            compare: { compare($0, with: $1) },
            debrief: { model.openAsProject($0, template: ProjectTemplate.coachingDebrief, then: .debrief) },
            remove: { remove($0.map(\.id)) },
            move: { move($0.map(\.id), to: $1) },
            moveToOwnDays: { moveToOwnDays($0.map(\.id)) },
            fillWeather: { fillWeather($0.map(\.id)) },
            findSessions: { searchFocused = true },
            takeTour: { model.tourStep = 0 },
            showGettingStarted: showGettingStartedNow,
            addFiles: addFiles,
            exportLogbook: { exportLogbook(includingFiles: $0) },
            exportCSV: { exportCSV(laps: $0) },
            exportMarkdown: exportMarkdown,
            importLogbook: importLogbook, definition: definitionActionsOnShow)
    }

    /// The list's column at its narrowest: never narrower than its toolbar (#803). On macOS 26.7 a
    /// column too narrow for its toolbar items does not put them in the overflow menu; they run on
    /// over the session's edge. The view picker and the list's three buttons take 471 points from the
    /// sidebar's edge on macOS 26.7, whose toolbar draws the picker 318 points wide, and about 455
    /// on macOS 27, whose picker is 302 (both measured since the picker gained Analysis, #616). So
    /// the column keeps 480 points before macOS 27, and its 460 from it, where more would only take
    /// room from the session's detail (#626).
    ///
    /// With the toolbar's labels shown (Icon and Text, #809) each item is as wide as its label, and
    /// neither macOS 26.7 nor macOS 27 puts what does not fit in the overflow menu either. Export or
    /// Import's label ends 617 points from the sidebar's edge on macOS 26.7, and about 601 on 27,
    /// whose picker is narrower: the column keeps 630 on both. Text Only, which 26.7's toolbar menu
    /// no longer offers but a preference from an earlier macOS can still ask for, draws the same as
    /// Icon and Text there. The window widens itself when the mode changes in a window too narrow
    /// for it.
    static func sessionsColumnMinimum(for mode: NSToolbar.DisplayMode) -> CGFloat {
        switch mode {
        case .iconAndLabel, .labelOnly: 630
        default: if #available(macOS 27, *) { 460 } else { 480 }
        }
    }

    /// The list's column at its narrowest, for the toolbar as it is shown now.
    var sessionsColumnMinimum: CGFloat { Self.sessionsColumnMinimum(for: toolbarDisplayMode) }

    /// Over the session's column (#503): what is done with the session chosen.
    @ToolbarContentBuilder var sessionToolbar: some CustomizableToolbarContent {
        ToolbarItem(id: "newProject", placement: .primaryAction) {
            newProjectMenu
                .help(newProjectHelp)
                .accessibilityLabel("New Video")
                .accessibilityIdentifier("logbook.newProject")
        }
    }

    /// Over the list's column, customizable (#450): View ▸ Customize Toolbar… offers Icon and Text
    /// for the buttons that are otherwise icons alone, and lets the user drop the ones they never
    /// use.
    @ToolbarContentBuilder var logbookToolbar: some CustomizableToolbarContent {
        ToolbarItem(id: "view", placement: .principal) {
            Picker("View", selection: $view) {
                ForEach(LogbookView.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help(LogbookView.pickerHelp)
            .accessibilityIdentifier("logbook.view")
        }
        .customizationBehavior(.disabled)
        ToolbarItem(id: "newTrackDay", placement: .primaryAction) {
            Button("New Track Day…", systemImage: "calendar.badge.plus") {
                model.newDayRequested = true
            }
            .help("Begin a day: the date, the circuit, the car — before any file exists (⌥⌘N)")
            .accessibilityIdentifier("logbook.newTrackDay")
        }
        ToolbarItem(id: "addFiles", placement: .primaryAction) {
            Button("Add Files…", systemImage: "doc.badge.plus", action: addFiles)
                .help(
                    "Enter a day's data files and camera clips: on the day chosen in the sidebar, "
                        + "else each on the day its date and circuit say"
                )
                .accessibilityIdentifier("logbook.addTrackDay")
        }
        ToolbarItem(id: "transfer", placement: .primaryAction) {
            Menu {
                Button("Export Logbook…") { exportLogbook(includingFiles: false) }
                Button("Export Logbook with Data Files…") { exportLogbook(includingFiles: true) }
                Divider()
                Button("Export Sessions as CSV…") { exportCSV(laps: false) }
                Button("Export Laps as CSV…") { exportCSV(laps: true) }
                Button("Export Logbook as Markdown…") { exportMarkdown() }
                Divider()
                // A logbook exported from this app, read back in: not data files, which are Add Files….
                Button("Import Logbook Export…") { importLogbook() }
            } label: {
                Label(toolbarMenu: "Export or Import", systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel("Export or Import")
            .help("Take the logbook with you as files, as CSV or Markdown, or read an export back in")
            .accessibilityIdentifier("logbook.transfer")
        }
    }
}

// Out of LogbookWindow.swift, which holds the window's layout.
extension LogbookWindow {
    // MARK: - Into a project

    /// A new project with the session's data file, its clips and `template` (#394).
    func openAsProject(_ entry: LogbookEntry, template: ProjectTemplate?) {
        model.openAsProject(entry, template: template)
    }

    func addToCurrentProject(_ entry: LogbookEntry) {
        guard let editor = active.editor, let url = entry.resolveFile() else { return }
        editor.addData(at: url, fromLogbook: true)
        NSApp.activate()
    }
}

extension LogbookWindow.LogbookView {
    /// What the view shows, for the picker's help tag.
    var summary: String {
        switch self {
        case .sessions: "the sessions"
        case .trends: "how the lap times and corners moved across visits to a circuit"
        case .season: "a year on one page"
        case .analysis: "the selected session's laps as data"
        }
    }
    /// The picker's help tag: every view, in order, and its key (⌘1 for the first, as View
    /// has them). It named three of the four and left out Analysis (#820).
    static var pickerHelp: String {
        let views = allCases.map(\.summary)
        let keys = allCases.indices.map { "⌘\($0 + 1)" }.joined(separator: ", ")
        let list = views.dropLast().joined(separator: "; ") + "; or " + (views.last ?? "")
        return list.prefix(1).uppercased() + list.dropFirst() + " (\(keys))"
    }

    /// Help ▸ Keyboard Shortcuts' line for the views, from the views themselves and the keys View
    /// gives them, as the help tag is: the line named three views for a release after the fourth
    /// came (#866).
    static var shortcutsLine: (keys: String, action: String) {
        let keys = allCases.indices.map { "⌘\($0 + 1)" }.joined(separator: " / ")
        return (keys, "In the Logbook: " + allCases.map { $0.title.lowercased() }.joined(separator: ", "))
    }
}
