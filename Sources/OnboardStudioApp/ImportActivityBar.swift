import MediaKit
import SwiftUI

/// Along the foot of the Logbook's sessions while files are added with their sheet away (#664):
/// how far the reading has got, a button that brings the sheet back, and Stop (#757). Nothing in the window
/// said an import was still running, and sessions arrived in the table for a minute unexplained.
struct ImportActivityBar: View {
    private var runs = ImportRuns.shared

    var body: some View {
        if let run = runs.inBackground.first {
            let activity = run.activity
            let others = runs.inBackground.count - 1
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 10) {
                    ProgressView(value: activity.fraction)
                        .controlSize(.small)
                        .frame(width: 120)
                        .accessibilityLabel("Adding files to the logbook")
                    Text(others > 0 ? "\(activity.line) \(others) more to add after." : activity.line)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("logbook.import.line")
                    if activity.canStop || activity.isStopping {
                        Button("Stop", action: run.stop)
                            .controlSize(.small)
                            .disabled(activity.isStopping)
                            .help(TrackDayImport.Activity.stopHelp)
                            .accessibilityIdentifier("logbook.import.stop")
                    }
                    Button(activity.showTitle) { run.showSheet() }
                        .controlSize(.small)
                        .help("Show the files being added and what happened to each")
                        .accessibilityIdentifier("logbook.import.show")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .background(.bar)
        }
    }
}

/// What the Logbook is doing on its own, at the foot of its list: sessions read again for a mapping
/// that changed (#932) or for a circuit's start/finish line (#934), and files being added.
struct LogbookActivityBars: View {
    var body: some View {
        VStack(spacing: 0) {
            MappingReadingBar()
            CircuitTimingBar()
            ImportActivityBar()
        }
    }
}

/// The Logbook's empty list while files are read into it (#757): it said "No Track Days Yet" and
/// offered to add a first day while the first day was being added.
struct ImportFillingView: View {
    let run: TrackDayImportRun

    var body: some View {
        ContentUnavailableView {
            Label("Adding Files", systemImage: "tray.and.arrow.down")
        } description: {
            Text(
                run.activity.fillingSentence
                    + " The track days appear here when the files are in, and the report says what was added."
            )
            .accessibilityIdentifier("logbook.empty.filling")
        } actions: {
            if run.isInBackground {
                Button(run.activity.showTitle) { run.showSheet() }
                    .accessibilityIdentifier("logbook.empty.showProgress")
            }
        }
    }
}
