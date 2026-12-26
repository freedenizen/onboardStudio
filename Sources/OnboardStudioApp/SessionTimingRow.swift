import ProjectModel
import SwiftUI

/// *Laps timed by*, in a session's detail (#934): what timed the laps under it, spelt out, and the way to change
/// it. Belongs inside a `Grid`: its body is one row.
struct SessionTimingRow: View {
    let entry: LogbookEntry
    private var model = LogbookModel.shared

    init(entry: LogbookEntry) { self.entry = entry }

    var body: some View {
        // Runs have a start and a finish of their own (#552).
        if !entry.isRuns {
            GridRow(alignment: .firstTextBaseline) {
                Text("Laps timed by").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    if model.retiming.contains(entry.id) || model.circuitRetimer.reading.contains(entry.id) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Timing the laps…")
                        }
                        .accessibilityElement(children: .combine)
                    } else {
                        Text(words).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("logbook.detail.timing")
                    }
                    Button(StartFinishRequest.title) { model.startFinish = StartFinishRequest(entry: entry) }
                        .buttonStyle(.link)
                        .help("Say what times this session's laps, and place a start/finish line")
                        .accessibilityIdentifier("logbook.detail.startFinish")
                }
            }
            // Again when Undo has taken back what was noted of it, or its file is somewhere else now.
            .task(id: Looked(id: entry.id, isNoted: entry.lapTiming != nil, path: entry.file.path)) {
                await model.lookForTiming(of: entry.id)
            }
        }
    }

    private struct Looked: Hashable {
        var id: UUID
        var isNoted: Bool
        var path: String
    }

    private var words: String { entry.timingWords(search: model.timingSearch[entry.id] ?? .underWay) }
}
