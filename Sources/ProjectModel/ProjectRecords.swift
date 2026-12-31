// MARK: - What happened to a project, which Undo does not take back

extension Project {
    /// This project with what `current` records of what happened to it rather than what it draws
    /// — that a video was exported from it, that a question was answered (#935) — which an undo restoring this snapshot
    /// keeps (#793).
    public func keepingRecords(of current: Project) -> Project {
        var kept = self
        kept.exported = current.exported
        kept.draftName = current.draftName
        kept.isPlanAnswered = current.isPlanAnswered
        kept.answeredTraffic = current.answeredTraffic
        kept.keepAnswers(of: current)
        return kept
    }
}
