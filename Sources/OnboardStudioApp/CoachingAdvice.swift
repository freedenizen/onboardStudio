import SwiftUI

/// What the coach has to say, over the table of every corner, which keeps some rows whatever the window's size (#1077).
///
/// The advice is as tall as its words: the cards say everything in full (#458), and are taller the narrower a corner's
/// detail leaves them. Where the window has not that much room beside the table's least, it is the advice that scrolls.
/// With room for both, neither is any different: the advice has its height, and the table the rest.
struct AdviceAboveTable<Advice: View, Rows: View>: View {
    /// The lines of the plan, which ends the advice. Its end is shown when it is given more: they would come below what
    /// is on show, and so would the button that added them.
    let planLines: Int
    @ViewBuilder let advice: Advice
    @ViewBuilder let table: Rows

    /// How tall the advice is, once it has been laid out.
    @State private var needed = CGFloat.infinity
    @State private var given = CGFloat.zero
    @State private var position = ScrollPosition(edge: .top)
    @State private var gainedLines = false

    private struct PlanEnd: Equatable {
        let lines: Int
        let at: CGFloat
    }

    private var isCut: Bool { given + 1 < needed }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                advice
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        needed = $0
                    }
            }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize)
            // Hidden until scrolled on most Macs: shown a moment, it says that there is more.
            .scrollIndicatorsFlash(trigger: isCut)
            // Once the lines are laid out, and so there to be scrolled to.
            .onChange(of: PlanEnd(lines: planLines, at: needed)) { old, new in
                if new.lines > old.lines { gainedLines = true }
                guard gainedLines, new.at != old.at else { return }
                gainedLines = false
                withAnimation { position.scrollTo(edge: .bottom) }
            }
            .frame(maxHeight: needed)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                given = $0
            }
            // An edge to go under, as what is cut has none of its own.
            .overlay(alignment: .bottom) { if isCut { Divider() } }
            // All it needs, but for the table's least.
            .layoutPriority(1)
            table.frame(minHeight: CoachingAdvice.leastTableHeight)
        }
    }
}

enum CoachingAdvice {
    /// The table's header, two rows and the top of a third, which says that there are more. What it had at the window's
    /// default size with no corner's detail open is a little more than that, so nothing moves there.
    static let leastTableHeight: CGFloat = 100
}
