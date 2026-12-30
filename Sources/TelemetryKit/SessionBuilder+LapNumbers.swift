import Foundation

extension SessionBuilder {
    /// Contiguous runs of the same lap number become laps. The first run is marked incomplete
    /// when the data starts mid-lap (its number is not 0) and the last run is incomplete because
    /// the file ends before the next boundary.
    ///
    /// A column that is blank until its first number does not start mid-lap (#477): the number
    /// appears where the lap begins. RaceChrono leaves its lap column empty until the car first
    /// crosses the line, and the lap that starts there is a whole one — it was read as incomplete
    /// because it is numbered 1 and not 0.
    ///
    /// No lap runs from one of `recordings` into the next (#1004), as none does that is timed from a line
    /// (`LapDetector`): the one being driven at a stop ends there, unfinished. After the resume the column may
    /// be blank until the line is crossed, or still have that lap's number: the way back to the line is no lap
    /// either way. One numbered from a later recording's first sample began with it and not at the line.
    static func lapsFromLapNumbers(
        _ channel: Channel, recordings: [ClosedRange<Double>], sessionStart: Double, sessionEnd: Double?,
        legacyFirstLap: Bool
    ) -> [Lap] {
        guard !channel.isEmpty else { return [] }
        let beginsWithTheData = legacyFirstLap || channel.times[0] <= sessionStart
        // Lap numbers are small integers; anything else (a corrupt file) is clamped, not trapped on.
        func lapNumber(_ value: Double) -> Int { Int(min(max(value.isFinite ? value.rounded() : 0, -1e6), 1e6)) }
        struct Run {
            var number: Int
            var start: Double
            /// The recording it began in.
            var recording: Int
        }
        var runs: [Run] = []
        var recording = 0
        for (time, value) in zip(channel.times, channel.values) {
            while recording + 1 < recordings.count, time > recordings[recording].upperBound { recording += 1 }
            let number = lapNumber(value)
            if number != runs.last?.number { runs.append(Run(number: number, start: time, recording: recording)) }
        }
        var laps: [Lap] = []
        for (index, run) in runs.enumerated() {
            let next = index + 1 < runs.count ? runs[index + 1] : nil
            if run.recording < recordings.count - 1, next?.recording != run.recording {
                let stop = min(recordings[run.recording].upperBound, sessionEnd ?? .infinity)
                if run.start < stop {
                    laps.append(Lap(number: run.number, start: run.start, end: stop, isComplete: false))
                }
                continue
            }
            let isFirstPartial = index == 0 && run.number != 0 && beginsWithTheData
            let beganWithItsRecording = run.recording > 0 && run.start <= recordings[run.recording].lowerBound
            laps.append(
                Lap(
                    number: run.number, start: run.start, end: next?.start ?? sessionEnd,
                    isComplete: next != nil && !isFirstPartial && !beganWithItsRecording))
        }
        return laps
    }
}
