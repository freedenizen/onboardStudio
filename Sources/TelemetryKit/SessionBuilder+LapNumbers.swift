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
    /// either way. That number where the line is crossed is the next lap, given it again. One numbered from a later
    /// recording's first sample began with it and not at the line.
    ///
    /// Laps are looked up by their numbers, so no two may have the same (`LapCount`).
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
            /// The recording it is in.
            var recording: Int
            /// Still the number of the lap that the stop cut short, from the first sample after the resume.
            var isWayBack = false
        }
        var runs: [Run] = []
        var recording = 0
        for (time, value) in zip(channel.times, channel.values) {
            while recording + 1 < recordings.count, time > recordings[recording].upperBound { recording += 1 }
            let number = lapNumber(value)
            let last = runs.last
            guard number != last?.number || recording != last?.recording else { continue }
            let carriesOn = number == last?.number && time <= recordings[recording].lowerBound
            runs.append(Run(number: number, start: time, recording: recording, isWayBack: carriesOn))
        }
        var laps: [Lap] = []
        var count = LapCount()
        for (index, run) in runs.enumerated() where !run.isWayBack {
            let number = count.number(of: run.number, in: run.recording)
            let next = index + 1 < runs.count ? runs[index + 1] : nil
            if run.recording < recordings.count - 1, next?.recording != run.recording {
                let stop = min(recordings[run.recording].upperBound, sessionEnd ?? .infinity)
                if run.start < stop {
                    laps.append(Lap(number: number, start: run.start, end: stop, isComplete: false))
                    count.give(number)
                }
                continue
            }
            let isFirstPartial = index == 0 && run.number != 0 && beginsWithTheData
            let beganWithItsRecording = run.recording > 0 && run.start <= recordings[run.recording].lowerBound
            count.give(number)
            laps.append(
                Lap(
                    number: number, start: run.start, end: next?.start ?? sessionEnd,
                    isComplete: next != nil && !isFirstPartial && !beganWithItsRecording))
        }
        return laps
    }

    /// `markers`, in the order of their times, with a number each where the file's list of laps starts again in one of
    /// `recordings`.
    static func numberedOn(_ markers: [RawLapMarker], recordings: [ClosedRange<Double>]) -> [RawLapMarker] {
        guard recordings.count > 1 else { return markers }
        var count = LapCount()
        return markers.map { marker in
            let began = marker.start ?? marker.time
            let recording = recordings.firstIndex { began <= $0.upperBound } ?? recordings.count - 1
            var numbered = marker
            numbered.number = count.number(of: marker.number, in: recording)
            count.give(numbered.number)
            return numbered
        }
    }
}

/// The numbers of the laps of a session that was stopped and resumed (#1004), taken in the order they were driven. A
/// recording that begins with a number already given, that of the lap cut short once more or 1 again, is counted on from
/// the last instead: laps are looked up by their numbers, and of two alike the wrong one would be found. A corrupt file
/// may have any number, so what is added may go round, and does not trap.
private struct LapCount {
    private var highest = Int.min
    /// What is added to the numbers of `recording`, that of the lap before.
    private var added = 0
    private var recording = 0

    /// The number of a lap that the file gives `number` in `recording`.
    mutating func number(of number: Int, in recording: Int) -> Int {
        if recording != self.recording {
            self.recording = recording
            added = number > highest ? 0 : highest &+ 1 &- number
        }
        return number &+ added
    }

    /// There is a lap of this number.
    mutating func give(_ number: Int) { highest = max(highest, number) }
}
