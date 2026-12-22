import Foundation

/// Finds one side's edge along the whole lap at once: at each place the offset where tarmac ends, paid for
/// by the difference from the places before and after.
struct EdgeSearch {
    /// An edge found: metres out, and how much more like tarmac the road is inside it than just beyond.
    struct Side {
        var offsets: [Double]
        var certainty: [Double]
        /// The edge is as far out as was looked, so it is further, or there is none.
        var isAtReach: [Bool]
    }

    let options: EdgeMeasurement.Options
    let isClosed: Bool

    private var beyond: Int { max(Int((options.beyondMeters / options.sampleMeters).rounded()), 1) }
    /// The offsets an edge can have, counted in samples.
    private var first: Int { max(Int((options.nearestEdge / options.sampleMeters).rounded(.up)), 1) }
    private var last: Int { max(Int((options.reachMeters / options.sampleMeters).rounded()), first) }

    /// `profiles` are how like tarmac each place out from the line is, one for each station.
    func edge(along profiles: [[Float]]) -> Side {
        let sums = profiles.map { profile in
            profile.reduce(into: [Float(0)]) { sums, likeness in sums.append((sums.last ?? 0) + likeness) }
        }
        let scores = sums.map { sums in (first...last).map { score(of: $0, sums) } }
        let path = path(through: scores, certainty: { certainty(of: first + $1, sums[$0]) }).map { first + $0 }
        return Side(
            offsets: path.map { Double($0) * options.sampleMeters },
            certainty: path.enumerated().map { certainty(of: $1, sums[$0]) }, isAtReach: path.map { $0 >= last })
    }

    /// Tarmac inside the edge counts for it, tarmac just outside against it, and what is further out does
    /// not matter.
    private func score(of edge: Int, _ sums: [Float]) -> Float {
        let inside = sums[edge] - 0.5 * Float(edge)
        let outside = 0.5 * Float(beyond) - (sums[edge + beyond] - sums[edge])
        return inside + outside
    }

    private func certainty(of edge: Int, _ sums: [Float]) -> Double {
        Double(sums[edge] / Float(edge) - (sums[edge + beyond] - sums[edge]) / Float(beyond))
    }

    // MARK: - All the places together

    /// The best choice at each station. Round a loop the last and the first are neighbours like any others:
    /// the lap is gone round twice to find what the most certain station should have, then once from that
    /// station back to itself with it held there.
    private func path(through scores: [[Float]], certainty: (Int, Int) -> Double) -> [Int] {
        let count = scores.count
        guard isClosed, count > 1 else { return chain(Array(scores.indices), scores) }
        let twice = chain((0..<2 * count).map { $0 % count }, scores)
        // Away from both ends of it, where nothing before or after had a say.
        let middle = (0..<count).map { index in index < count / 2 ? twice[index + count] : twice[index] }
        let anchor = middle.indices.max { certainty($0, middle[$0]) < certainty($1, middle[$1]) } ?? 0
        let round = chain((0...count).map { (anchor + $0) % count }, scores, held: middle[anchor])
        var path = middle
        for turn in 0..<count { path[(anchor + turn) % count] = round[turn] }
        return path
    }

    /// The choices along `stations` with the most score, less the cost of each change; `held` fixes the
    /// first and the last.
    private func chain(_ stations: [Int], _ scores: [[Float]], held: Int? = nil) -> [Int] {
        guard let start = stations.first else { return [] }
        let choices = last - first + 1
        let cost = Float(options.stepCost * options.sampleMeters)
        func allowed(_ total: [Float]) -> [Float] {
            guard let held else { return total }
            return total.indices.map { $0 == held ? total[$0] : -.infinity }
        }
        var total = allowed(scores[start])
        // For every station but the first, which choice of the one before each choice comes from.
        var from: [[Int32]] = []
        from.reserveCapacity(stations.count)
        for station in stations.dropFirst() {
            var origin = (0..<Int32(choices)).map(\.self)
            for choice in 1..<max(choices, 1) where total[choice - 1] - cost > total[choice] {
                total[choice] = total[choice - 1] - cost
                origin[choice] = origin[choice - 1]
            }
            for choice in (0..<max(choices - 1, 0)).reversed() where total[choice + 1] - cost > total[choice] {
                total[choice] = total[choice + 1] - cost
                origin[choice] = origin[choice + 1]
            }
            from.append(origin)
            for choice in 0..<choices { total[choice] += scores[station][choice] }
        }
        total = allowed(total)
        var best = total.indices.max { total[$0] < total[$1] } ?? 0
        var path = [best]
        for origin in from.reversed() {
            best = Int(origin[best])
            path.append(best)
        }
        return path.reversed()
    }
}
