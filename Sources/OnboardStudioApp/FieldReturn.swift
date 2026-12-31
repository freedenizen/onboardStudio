import SwiftUI

extension View {
    /// `onSubmit` for a field that keeps what is typed as a draft: Return commits it as the view is now.
    ///
    /// SwiftUI goes on calling the `onSubmit` a field had when its words last changed. One that writes a copy of more
    /// than its own words, such as the whole session, wrote it as it was then: a weather chosen while the tyres or the
    /// car were being typed was put back by Return, and not by leaving the field (#1055, #1058).
    ///
    /// It is committed at once, and not with the view's next update: the default button of a sheet answers the same
    /// Return, and Export… reads the bit rate then.
    func onReturn(perform commit: @escaping () -> Void) -> some View {
        modifier(FieldReturn(commit: commit))
    }
}

private struct FieldReturn: ViewModifier {
    /// Today's commit, for an `onSubmit` of whatever day.
    @MainActor final class Latest {
        var commit: () -> Void = {}
    }

    let commit: () -> Void
    @State private var latest = Latest()

    func body(content: Content) -> some View {
        latest.commit = commit
        return content.onSubmit { [latest] in latest.commit() }
    }
}
