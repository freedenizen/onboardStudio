import Foundation

/// A channel as a line across a stretch of time, with no more points than can be seen (#936): over a long drive the
/// lowest and the highest reading of each column, so that no peak is lost, and close up every reading.
public struct ChannelTrace: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public var time: Double
        /// From 0, the channel's lowest reading in the whole file, to 1, its highest.
        public var height: Double

        public init(time: Double, height: Double) {
            self.time = time
            self.height = height
        }
    }

    public var points: [Point]

    /// `channel` with `offset` added to its times, over `span` in `columns` columns. The line runs on to the readings
    /// just outside `span`, so that it does not stop short of its edges; it has no point where the channel has none
    /// there.
    public init(_ channel: Channel, offset: Double = 0, over span: ClosedRange<Double>, columns: Int) {
        points = []
        let width = span.upperBound - span.lowerBound
        guard let low = channel.minValue, let high = channel.maxValue, width > 0, columns > 0 else { return }
        let times = channel.times
        func point(_ index: Int) -> Point {
            let height = high > low ? (channel.values[index] - low) / (high - low) : 0.5
            return Point(time: times[index] + offset, height: height)
        }
        let first = max(0, times.firstIndex(atOrAfter: span.lowerBound - offset) - 1)
        let end = min(times.count, times.firstIndex(atOrAfter: span.upperBound - offset) + 1)
        guard first < end, times[end - 1] + offset >= span.lowerBound, times[first] + offset <= span.upperBound
        else { return }
        guard end - first > columns * 2 else {
            points = (first..<end).map(point)
            return
        }
        // The first and the last of each column are left out: at this many readings to a column nobody could tell.
        struct Column { var index, low, high: Int }
        var column: Column?
        func close() {
            guard let column else { return }
            for index in Set([column.low, column.high]).sorted() { points.append(point(index)) }
        }
        for index in first..<end {
            let across = (times[index] + offset - span.lowerBound) / width * Double(columns)
            let at = Int(min(max(across, -1), Double(columns)).rounded(.down))
            guard let now = column, now.index == at else {
                close()
                column = Column(index: at, low: index, high: index)
                continue
            }
            if channel.values[index] < channel.values[now.low] { column?.low = index }
            if channel.values[index] > channel.values[now.high] { column?.high = index }
        }
        close()
    }
}

extension DataAlignment {
    /// How a channel of two recordings compares with the one placed against the other, wherever that is (#936).
    public struct Agreement: Sendable, Equatable {
        /// Seconds both have the channel for.
        public var overlap: Double
        /// The correlation there; `nil` when they share too little to say (#842), or one of them does not change.
        public var score: Double?
    }

    /// `other` against `reference` by `role`, with `offset` added to the times of `other`; `nil` when one lacks it.
    public static func agreement(
        of other: TelemetrySession, with reference: TelemetrySession, by role: ChannelRole, offset: Double,
        rate: Double = 5
    ) -> Agreement? {
        guard let a = other[role], let b = reference[role], let from = a.firstTime, let to = a.lastTime,
            let first = b.firstTime, let last = b.lastTime
        else { return nil }
        let (start, end) = (max(from + offset, first), min(to + offset, last))
        let overlap = max(0, end - start)
        guard overlap >= defaultMinimumOverlap else { return Agreement(overlap: overlap) }
        let pairs = (0...Int(overlap * rate)).compactMap { index -> (Double, Double)? in
            let time = start + Double(index) / rate
            guard let x = a.value(at: time - offset), let y = b.value(at: time) else { return nil }
            return (x, y)
        }
        let count = Double(pairs.count)
        let (meanX, meanY) = (pairs.reduce(0) { $0 + $1.0 } / count, pairs.reduce(0) { $0 + $1.1 } / count)
        var (xx, yy, xy) = (0.0, 0.0, 0.0)
        for (x, y) in pairs {
            xx += (x - meanX) * (x - meanX)
            yy += (y - meanY) * (y - meanY)
            xy += (x - meanX) * (y - meanY)
        }
        guard xx > 1e-9, yy > 1e-9 else { return Agreement(overlap: overlap) }
        return Agreement(overlap: overlap, score: xy / (xx * yy).squareRoot())
    }
}
