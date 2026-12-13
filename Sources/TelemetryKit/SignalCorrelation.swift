import Foundation

/// Finds the time offset between two uniformly sampled signals by normalised cross-correlation.
/// Used to line a data log up with a video from what they both record: the car moving.
public enum SignalCorrelation {
    public struct Result: Sendable, Equatable {
        /// Seconds to add to a time on the short signal's axis to reach the same instant on the
        /// long signal's axis.
        public let offset: Double
        /// Pearson correlation at the best offset, −1…1.
        public let score: Double
        /// How much the best peak stands out from the next best one away from it, 0…1.
        public let prominence: Double
        /// Seconds the two signals lay over each other at the best offset, first shared sample to
        /// last: what the score was worked out from. A strong score over a second or two says
        /// little (#842).
        public let overlap: Double
        /// Whether any placement far enough from the best was tried to be its rival. Without one,
        /// `prominence` is 1 for want of anything to beat, not because the match stood out.
        public let hasRival: Bool

        public init(
            offset: Double, score: Double, prominence: Double, overlap: Double = 0, hasRival: Bool = true
        ) {
            self.offset = offset
            self.score = score
            self.prominence = prominence
            self.overlap = overlap
            self.hasRival = hasRival
        }
    }

    /// Resamples an irregular series to `rate` Hz with linear interpolation, starting at the
    /// first sample. Returns the series and its start time.
    public static func resample(times: [Double], values: [Double], rate: Double) -> (start: Double, values: [Double]) {
        guard let first = times.first, let last = times.last, last > first, rate > 0 else { return (0, []) }
        let count = Int(((last - first) * rate).rounded(.down)) + 1
        var out = [Double](repeating: 0, count: count)
        var cursor = 0
        for index in 0..<count {
            let t = first + Double(index) / rate
            while cursor + 1 < times.count, times[cursor + 1] < t { cursor += 1 }
            if cursor + 1 < times.count {
                let span = times[cursor + 1] - times[cursor]
                let f = span > 0 ? (t - times[cursor]) / span : 0
                out[index] = values[cursor] + (values[cursor + 1] - values[cursor]) * min(max(f, 0), 1)
            } else {
                out[index] = values[cursor]
            }
        }
        return (first, out)
    }

    /// Removes slow drift (moving average over `window` samples) and scales to unit variance.
    /// A `window` of 0 removes the plain mean instead of a moving average.
    public static func normalise(_ values: [Double], window: Int) -> [Double] {
        guard values.count > 1 else { return values.map { _ in 0 } }
        let half = window > 0 ? max(1, window / 2) : values.count
        var prefix = [Double](repeating: 0, count: values.count + 1)
        for (index, value) in values.enumerated() { prefix[index + 1] = prefix[index] + value }
        var detrended = [Double](repeating: 0, count: values.count)
        for index in 0..<values.count {
            let lo = max(0, index - half)
            let hi = min(values.count, index + half + 1)
            let mean = (prefix[hi] - prefix[lo]) / Double(hi - lo)
            detrended[index] = values[index] - mean
        }
        let variance = detrended.reduce(0) { $0 + $1 * $1 } / Double(values.count)
        guard variance > 1e-12 else { return detrended.map { _ in 0 } }
        let scale = 1 / variance.squareRoot()
        return detrended.map { $0 * scale }
    }

    /// How placements of different overlap are weighed against each other.
    public enum Ranking: Sendable, Equatable {
        /// The highest Pearson correlation, however little data is behind it: right when every
        /// placement tried overlaps by much the same amount, as in motion sync.
        case correlation
        /// The correlation most surely high for the data behind it: Fisher's z less `confidence`
        /// standard errors, counting one independent reading every `independentEvery` seconds.
        /// A long overlap at 0.9 beats a short one at 0.95, which a lucky stretch can reach (#842).
        /// (Fisher's z times the root of the samples, how unlikely a correlation is by chance, was
        /// tried and lost: over repeating laps it chose a placement a lap away over ten minutes,
        /// at about 0.7, before a true overlap of a minute at 0.9.)
        case lowerBound(confidence: Double, independentEvery: Double)
    }

    /// Slides `short` along `long` (both at `rate` Hz, both starting at time 0 of their own axes)
    /// and returns the offset ranked best by `ranking` — the highest Pearson correlation unless
    /// asked otherwise. At least `minimumOverlap` (fraction of `short`) must overlap. `nil` when
    /// either signal is flat or too short. `score` is always the plain correlation.
    public static func bestOffset(
        short: [Double], long: [Double], rate: Double, minimumOverlap: Double = 0.7, rivalDistance: Double = 20,
        ranking: Ranking = .correlation
    ) -> Result? {
        let a = short
        let b = long
        guard a.count >= 8, b.count >= 8, rate > 0 else { return nil }
        let minOverlap = max(8, Int(Double(a.count) * minimumOverlap))
        // Lag k means a[i] lines up with b[i + k].
        let first = -(a.count - minOverlap)
        let last = b.count - minOverlap
        guard last >= first else { return nil }
        var scores: [Placement] = []
        scores.reserveCapacity(last - first + 1)
        a.withUnsafeBufferPointer { pa in
            b.withUnsafeBufferPointer { pb in
                for lag in first...last {
                    let start = max(0, -lag)
                    let end = min(a.count, b.count - lag)
                    let n = end - start
                    guard n >= minOverlap else { continue }
                    var sa = 0.0
                    var sb = 0.0
                    var saa = 0.0
                    var sbb = 0.0
                    var sab = 0.0
                    for i in start..<end {
                        let x = pa[i]
                        let y = pb[i + lag]
                        sa += x
                        sb += y
                        saa += x * x
                        sbb += y * y
                        sab += x * y
                    }
                    let count = Double(n)
                    let cov = sab - sa * sb / count
                    let va = saa - sa * sa / count
                    let vb = sbb - sb * sb / count
                    guard va > 1e-9, vb > 1e-9 else { continue }
                    let r = cov / (va * vb).squareRoot()
                    scores.append(Placement(lag: lag, score: r, key: rank(r, samples: n, rate: rate, by: ranking)))
                }
            }
        }
        guard let best = scores.max(by: { $0.key < $1.key }), best.score > 0, best.key > 0 else { return nil }
        // The runner-up must be well away from the peak (a correlation peak is tens of seconds
        // wide when the signals are speed-like) to count as a rival alignment. It is weighed as the
        // best was: by correlation, or by what the ranking makes of it.
        let exclusion = Int(rivalDistance * rate)
        let rivals = scores.filter { abs($0.lag - best.lag) > exclusion }.map(\.key)
        let rival = rivals.max() ?? 0
        let prominence = min(max((best.key - max(rival, 0)) / best.key, 0), 1)
        let overlap = min(a.count, b.count - best.lag) - max(0, -best.lag)
        return Result(
            offset: Double(best.lag) / rate, score: best.score, prominence: prominence,
            overlap: Double(max(overlap - 1, 0)) / rate, hasRival: !rivals.isEmpty)
    }

    /// One placement tried: its lag in samples, its correlation, and what the ranking makes of it.
    private struct Placement {
        let lag: Int
        let score: Double
        let key: Double
    }

    /// What `ranking` makes of a correlation `r` over `samples` at `rate` Hz; for `.correlation`, `r`.
    static func rank(_ r: Double, samples: Int, rate: Double, by ranking: Ranking) -> Double {
        switch ranking {
        case .correlation:
            return r
        case .lowerBound(let confidence, let every):
            let independent = max(Double(samples) / max(rate * every, 1), 4)
            let z = atanh(min(max(r, -0.999_999), 0.999_999)) - confidence / (independent - 3).squareRoot()
            return tanh(z)
        }
    }
}
