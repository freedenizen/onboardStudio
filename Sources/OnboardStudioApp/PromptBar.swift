import SwiftUI

/// A bar above the preview that says one thing of the video, with its buttons and a way to put it away: the next step
/// (`NextStepBar`), or a question (`OldVideoProcessingBar`).
///
/// The detail is up to three lines, so the reason gauges draw nothing is not cut off (#755).
/// Beside the buttons it has room for that only in a wide window; in a narrow one the buttons go
/// on a row beneath it, and the words take the bar's width.
///
/// The bar never makes the window bigger. The window's minimum height is its content's, and that
/// is the height each view gives when offered none: a detail fixed at its wrapped height gave its
/// height at the narrowest width it could be offered — a word a line — and the window grew to twice
/// the screen. Bounded by a line limit, the detail is one line when offered no height. Which layout
/// is in use follows the width measured, rather than `ViewThatFits`, which falls back to its last
/// layout when offered nothing and would add the row of buttons to the minimum of a wide window.
struct PromptBar<Buttons: View>: View {
    /// The button that puts the bar away.
    struct Close {
        let name: String
        let help: String
        let identifier: String
        let action: () -> Void
    }

    let symbol: String
    let title: String
    let detail: String
    /// Of the bar; its title and its detail are this and `.title`, `.detail`.
    let identifier: String
    let close: Close
    let detailLines: Int
    let buttons: Buttons
    /// The bar's width and its buttons', as last laid out: what decides whether the buttons fit
    /// beside the words.
    @State private var width: CGFloat = .infinity
    @State private var buttonsWidth: CGFloat = 0
    /// Room the words need beside the buttons before they go beneath: that many lines of the longest
    /// detail there is.
    @ScaledMetric private var wordsWidth: CGFloat

    init(
        symbol: String, title: String, detail: String, identifier: String, close: Close, wordsWidth: CGFloat = 380,
        detailLines: Int = 3, @ViewBuilder buttons: () -> Buttons
    ) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.identifier = identifier
        self.close = close
        self.detailLines = detailLines
        self.buttons = buttons()
        _wordsWidth = ScaledMetric(wrappedValue: wordsWidth, relativeTo: .caption)
    }

    /// The icon, the spacing and the close button beside the words and the buttons.
    private var chrome: CGFloat { 90 }

    private var stacked: Bool { width - buttonsWidth - chrome < wordsWidth }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
        }
    }

    private var bar: some View {
        Group {
            if stacked {
                HStack(alignment: .top, spacing: 10) {
                    icon
                    VStack(alignment: .leading, spacing: 0) {
                        // The gap below the words gives way with them, as text does when the
                        // window is at its least height: fixed, it added its points to the
                        // window's minimum.
                        words
                            .padding(.bottom, 6)
                            .frame(minHeight: 0, alignment: .top)
                        measuredButtons
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    hide
                }
            } else {
                HStack(spacing: 10) {
                    icon
                    words.layoutPriority(1)
                    Spacer(minLength: 8)
                    measuredButtons
                    hide
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
    }

    private var icon: some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout.weight(.semibold))
                .lineLimit(2)
                .accessibilityIdentifier("\(identifier).title")
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .lineLimit(detailLines)
                .accessibilityIdentifier("\(identifier).detail")
                .help(detail)
        }
    }

    private var measuredButtons: some View {
        HStack(spacing: 10) { buttons }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                buttonsWidth = $0
            }
    }

    private var hide: some View {
        Button(action: close.action) {
            Image(systemName: "xmark")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(close.name)
        .help(close.help)
        .accessibilityIdentifier(close.identifier)
    }
}
