import SwiftUI

/// What a layout was told, kept for the test that laid it out. Layouts are asked on the main actor.
final class Kept<Value>: @unchecked Sendable {
    var all: [Value] = []
}

/// Asks its one view for its size at a height, as a stack or a window does, and keeps the answer.
struct Asking: Layout {
    let height: CGFloat?
    let answers: Kept<CGSize>

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        answers.all.append(subviews[0].sizeThatFits(ProposedViewSize(width: 700, height: height)))
        return CGSize(width: 700, height: 700)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A row that keeps the heights it was offered, and answers each as it is told.
struct Offered: View {
    let heights: Kept<CGFloat>
    let answer: @Sendable (CGFloat) -> CGFloat

    init(heights: Kept<CGFloat>, answer: @escaping @Sendable (CGFloat) -> CGFloat) {
        (self.heights, self.answer) = (heights, answer)
    }

    var body: some View { Row(heights: heights, answer: answer) { Color.clear } }

    private struct Row: Layout {
        let heights: Kept<CGFloat>
        let answer: @Sendable (CGFloat) -> CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            if let height = proposal.height { heights.all.append(height) }
            return CGSize(width: 100, height: answer(proposal.height ?? 10))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {}
    }
}
