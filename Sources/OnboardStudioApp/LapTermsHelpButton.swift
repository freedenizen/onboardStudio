import SwiftUI
import TelemetryKit

/// The help button beside a session's best lap in the Logbook (#761): it opens the user guide at
/// what the best, optimal and fastest rolling laps are. One for the three rows, at the first of
/// them, rather than one a row; each row's name has its own help tag.
struct LapTermsHelpButton: View {
    /// "lap", or "run" for a session on a point-to-point course, which has no rolling one (#552).
    let noun: String

    var body: some View {
        HelpLink { HelpLinks.open(.userGuide, section: LapTerm.guideSection) }
            .controlSize(.small)
            .help(
                noun == "lap"
                    ? "What the best, optimal and fastest rolling laps are, in the user guide"
                    : "What the best and optimal \(noun)s are, in the user guide"
            )
            .accessibilityLabel(
                noun == "lap"
                    ? "Help on Best, Optimal and Rolling Laps" : "Help on Best and Optimal \(noun.capitalized)s"
            )
            .accessibilityIdentifier("logbook.detail.lapTermsHelp")
    }
}
