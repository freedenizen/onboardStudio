import SwiftUI

/// What a bar at the foot of the Logbook's list says of something that is over (#1005): three lines at most, with
/// the whole of it in the help tag.
///
/// Never `fixedSize`. The window's least height counts what a bar there needs, asked at next to no width: words that
/// may take all the height they like then took one a letter, and the window grew to 2,000 points, off the screen.
struct LogbookBarWords: View {
    let words: String

    var body: some View {
        Text(words)
            .font(.callout)
            .lineLimit(3)
            .help(words)
    }
}
