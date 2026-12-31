import ProjectModel

extension CoachingSource {
    /// Compare in Video's layout: lap `number` beside what it is compared with, by the numbers they have in the video
    /// open on the session, whose laps may be its own. `nil` with no picture of both.
    func picturesCompared(
        lap number: Int, with reference: CoachingSettings.Reference, sessionBest: Int?
    ) -> LapComparisonSettings? {
        // With no video open on the session there is no picture to compare (#396).
        guard let editor, let input = inputInVideo, let coached = lapInVideo(number) else { return nil }
        let other: (input: InputID, lap: Int)?
        var splice: LapComparisonSettings.ComparedSplice?
        switch reference {
        case .sessionBest: other = sessionBest.flatMap(lapInVideo).map { (input.id, $0) }
        case .lap(let number): other = lapInVideo(number).map { (input.id, $0) }
        case .otherInput(let id, let number): other = (id, number)
        case .logbook: return nil  // its video is not in the project; add the session as an input to compare pictures
        case .fastestRolling:
            // A spliced lap's picture is cut from the laps it came from (#328).
            (other, splice) = ((input.id, coached), .fastestRolling)
        case .compositeOptimal: (other, splice) = ((input.id, coached), .compositeOptimal)
        }
        guard let other, splice != nil || other.lap != coached || other.input != input.id,
            let camera = editor.camera(for: input.id), let otherCamera = editor.camera(for: other.input)
        else { return nil }
        return LapComparisonSettings(
            lap: .init(dataInputID: input.id, videoInputID: camera, lap: coached),
            comparedLap: .init(dataInputID: other.input, videoInputID: otherCamera, lap: other.lap),
            layout: .sideBySide, comparedSplice: splice)
    }
}
