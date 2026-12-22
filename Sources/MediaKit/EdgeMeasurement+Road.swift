import Foundation
import TelemetryKit

/// Both edges together: which stretches cannot be trusted, and what stands there instead.
struct MeasuredRoad {
    let line: EdgeLine
    let options: EdgeMeasurement.Options
    /// Metres from the line, `[left, right]`, one for each station.
    private(set) var metres: [[Double]]
    private(set) var isSure: [[Bool]]
    /// The most the whole road may be across, from the usual width of what is certain.
    private(set) var widest = Double.infinity

    init(line: EdgeLine, left: EdgeSearch.Side, right: EdgeSearch.Side, options: EdgeMeasurement.Options) {
        self.line = line
        self.options = options
        metres = [left.offsets, right.offsets]
        isSure = [left, right].map { side in
            side.certainty.indices.map { side.certainty[$0] >= options.leastCertainty && !side.isAtReach[$0] }
        }
    }

    /// How much of the edges, both sides together, there is no doubt of.
    var certainShare: Double {
        let sure = isSure.reduce(0) { $0 + $1.filter(\.self).count }
        return Double(sure) / Double(max(2 * line.count, 1))
    }

    /// Doubts an edge that steps abruptly in or out and soon steps back by about as much. The edge of a road
    /// does not, but a shadow lying over it does, and so does an apron. The line crossing the road moves
    /// away from an edge too, but never so fast.
    mutating func findDetours() {
        let most = Int((options.longestDetour / line.step).rounded())
        for side in [0, 1] {
            // How much further out the edge is two places on.
            let steps = line.points.indices.map { index in
                line.station(index, movedBy: 2).map { metres[side][$0] - metres[side][index] } ?? 0
            }
            for index in line.points.indices where abs(steps[index]) >= options.stepMeters {
                let back = (1...max(most, 1)).first { ahead in
                    guard let from = line.station(index, movedBy: ahead), abs(steps[from]) >= options.stepMeters else {
                        return false
                    }
                    return abs(steps[from] + steps[index]) < max(abs(steps[from]), abs(steps[index])) / 2
                }
                guard let back else { continue }
                for ahead in 1...(back + 1) {
                    if let station = line.station(index, movedBy: ahead) { isSure[side][station] = false }
                }
            }
        }
    }

    /// Doubts the edge where the road is far wider than the circuit usually is, which is other tarmac beside
    /// it. The photo has a clear edge there too, only not the track's.
    mutating func findAdjoiningTarmac() {
        let widths = line.points.indices.filter { isSure[0][$0] && isSure[1][$0] }
            .map { metres[0][$0] + metres[1][$0] }.sorted()
        if !widths.isEmpty { widest = widths[widths.count / 2] * options.widestRoad }
        let wide = line.points.indices.filter { metres[0][$0] + metres[1][$0] > widest }
        if !wide.isEmpty {
            // The side that is out of keeping with itself is the one in doubt; the other only when the road is
            // still too wide with that one put right.
            let isWide = Set(wide)
            let usual = [0, 1].map { side in
                bridged(metres[side], where: { isSure[side][$0] && !isWide.contains($0) })
            }
            for index in wide {
                let off = [0, 1].map { metres[$0][index] - usual[$0][index] }
                let worse = off[1] > off[0] ? 1 : 0
                isSure[worse][index] = false
                if usual[worse][index] + metres[1 - worse][index] > widest { isSure[1 - worse][index] = false }
            }
        }
        for side in [0, 1] { widenDoubt(of: side) }
    }

    /// The way out to other tarmac and back takes a few stations, which are sure and not wide yet. Bridging
    /// from one of those would keep half the bulge.
    private mutating func widenDoubt(of side: Int) {
        let before = isSure[side]
        let most = Int((options.widerColour / line.step).rounded())
        for run in line.runs(where: { !before[$0] }) where run.count < line.count {
            for (end, way) in [(run.first, -1), ((run.first + run.count - 1) % line.count, 1)] {
                var here = end
                for _ in 0..<most {
                    guard let next = line.station(here, movedBy: way), before[next],
                        metres[side][next] < metres[side][here] - options.sampleMeters / 2
                    else { break }
                    isSure[side][next] = false
                    here = next
                }
            }
        }
    }

    /// Across a stretch in doubt the edge goes evenly from the certain place before to the one after; never
    /// nearer the line than laps together drove, nor, but for that, so far that the road is too wide.
    mutating func holdInUncertainStretches() {
        let driven = [line.driven.map { $0?.left ?? 0 }, line.driven.map { $0?.right ?? 0 }]
        for side in [0, 1] {
            let sure = isSure[side]
            let bridge = bridged(metres[side], where: { sure[$0] })
            for index in line.points.indices where !sure[index] {
                metres[side][index] = max(bridge[index], driven[side][index], options.nearestEdge)
            }
        }
        for index in line.points.indices {
            for side in [0, 1] where !isSure[side][index] {
                let room = widest - metres[1 - side][index]
                metres[side][index] = max(
                    min(metres[side][index], room), driven[side][index], options.nearestEdge)
            }
        }
    }

    /// `values` where `isKept`, and a straight line between them elsewhere; the nearest one beyond the ends of
    /// an open course. As they are when none is kept.
    private func bridged(_ values: [Double], where isKept: (Int) -> Bool) -> [Double] {
        var result = values
        for run in line.runs(where: { !isKept($0) }) where run.count < line.count {
            let before = line.station(run.first, movedBy: -1).map { values[$0] }
            let after = line.station(run.first, movedBy: run.count).map { values[$0] }
            guard let from = before ?? after, let to = after ?? before else { continue }
            for turn in 0..<run.count {
                let part = Double(turn + 1) / Double(run.count + 1)
                result[(run.first + turn) % line.count] = from + (to - from) * part
            }
        }
        return result
    }

    /// The edges, a step of the search smoothed out of them, with the longest stretches in doubt left out.
    func offsets() -> EdgeOffsets {
        let places = [0, 1].map { side -> [EdgeOffsets.Place] in
            var standing = isSure[side].map { $0 ? EdgeOffsets.Standing.known : .uncertain }
            for run in line.runs(where: { !isSure[side][$0] })
            where Double(run.count) * line.step > options.longestUncertain {
                for turn in 0..<run.count { standing[(run.first + turn) % line.count] = .estimated }
            }
            return zip(smoothed(metres[side]), standing).map(EdgeOffsets.Place.init(offset:standing:))
        }
        return EdgeOffsets(line: line, left: places[0], right: places[1])
    }

    private func smoothed(_ values: [Double]) -> [Double] {
        let half = Int(options.smoothingMeters / line.step) / 2
        guard half > 0, line.count > 2 * half else { return values }
        return values.indices.map { index in
            let near = (-half...half).compactMap { line.station(index, movedBy: $0).map { values[$0] } }.sorted()
            return near[near.count / 2]
        }
    }
}
