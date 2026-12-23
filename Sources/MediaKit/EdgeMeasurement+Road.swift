import Foundation
import TelemetryKit

/// Both edges together: which stretches cannot be trusted, and what stands there instead.
struct MeasuredRoad {
    let line: EdgeLine
    let options: EdgeMeasurement.Options
    /// Whether the laps can be believed about where they went, by the GPS they were logged with.
    let lapsAreSound: Bool
    /// How far out laps together drove, half a car included, `[left, right]`; 0 where nothing says.
    private let driven: [[Double]]
    /// Metres from the line, `[left, right]`, one for each station.
    private(set) var metres: [[Double]]
    private(set) var isSure: [[Bool]]
    /// The most the whole road may be across, from the usual width of what is certain.
    private(set) var widest = Double.infinity
    /// How much wider the road is at each station than it usually is for a way either side of there.
    private var excess: [Double] = []
    /// Where the laps went well beyond the edge the photo has: a doubt that no agreement takes away.
    private var isContradicted: [[Bool]]
    /// Where the photo has the edge about where the laps went, though it is in doubt.
    private var isAgreed: [[Bool]]

    init(
        line: EdgeLine, left: EdgeSearch.Side, right: EdgeSearch.Side, lapsAreSound: Bool = true,
        options: EdgeMeasurement.Options
    ) {
        self.line = line
        self.options = options
        self.lapsAreSound = lapsAreSound
        driven = [line.driven.map { $0?.left ?? 0 }, line.driven.map { $0?.right ?? 0 }]
        isContradicted = [[Bool]](repeating: [Bool](repeating: false, count: line.count), count: 2)
        isAgreed = isContradicted
        metres = [left.offsets, right.offsets]
        isSure = [left, right].map { side in
            side.certainty.indices.map { side.certainty[$0] >= options.leastCertainty && !side.isAtReach[$0] }
        }
        let widths = line.points.indices.filter { isSure[0][$0] && isSure[1][$0] }.map(across).sorted()
        if !widths.isEmpty { widest = widths[widths.count / 2] * options.widestRoad }
        let reach = min(Int((options.longestDetour / line.step).rounded()), (line.count - 1) / 2)
        excess = line.points.indices.map { index in
            let near = (-reach...reach).compactMap { line.station(index, movedBy: $0) }
                .filter { isSure[0][$0] && isSure[1][$0] }.map(across).sorted()
            return near.isEmpty ? 0 : across(index) - near[near.count / 2]
        }
    }

    /// How much of the edges, both sides together, there is no doubt of.
    var certainShare: Double {
        let sure = isSure.reduce(0) { $0 + $1.filter(\.self).count }
        return Double(sure) / Double(max(2 * line.count, 1))
    }

    /// The road from edge to edge at a station.
    private func across(_ station: Int) -> Double { metres[0][station] + metres[1][station] }

    /// Where a side's edge would be if it only carried on across the places not in `kept`: the road's width goes
    /// evenly from what it is before to what it is after, measured from the other edge where that is kept. The
    /// distance from the lap does so only where neither edge is: the lap crosses the road, and evenly from one
    /// distance to another is then not straight on. The nearest known distance beyond the ends of an open
    /// course; as it is when none is kept.
    private func carriedOn(_ side: Int, over kept: [[Bool]]) -> [Double] {
        var result = metres[side]
        for run in line.runs(where: { !kept[side][$0] }) where run.count < line.count {
            let stations = (0..<run.count).map { (run.first + $0) % line.count }
            let before = line.station(run.first, movedBy: -1)
            let after = line.station(run.first, movedBy: run.count)
            guard let first = before ?? after, let last = after ?? before else { continue }
            let hasOther = ([first, last] + stations).allSatisfy { kept[1 - side][$0] }
            func value(_ station: Int) -> Double { hasOther ? across(station) : metres[side][station] }
            for (turn, station) in stations.enumerated() {
                let part = Double(turn + 1) / Double(run.count + 1)
                let even = value(first) + (value(last) - value(first)) * part
                result[station] = hasOther ? even - metres[1 - side][station] : even
            }
        }
        return result
    }

    /// Doubts the edge where the road is far wider than the circuit usually is, which is other tarmac beside
    /// it. The photo has a clear edge there too, only not the track's.
    mutating func findAdjoiningTarmac() {
        for run in line.runs(where: { across($0) > widest }) where run.count < line.count {
            doubt(run.count, from: run.first, isWider: true)
        }
    }

    /// Doubts an edge where the road is for a short way much wider or narrower than it is either side of
    /// there, and gets so abruptly: an apron, or a shadow lying over the edge. A step by itself says nothing.
    /// Kerbs, strips of tarmac at the exits of corners and the mouths of other roads step the edge of any
    /// circuit.
    ///
    /// Told from the width, not from either edge: the lap crossing the road moves away from an edge, too.
    mutating func findDetours() {
        for isWider in [true, false] {
            let least = isWider ? options.leastWider : options.leastNarrower
            func far(_ station: Int) -> Double { isWider ? excess[station] : -excess[station] }
            // Well off somewhere, and all the way to where it is on the way back.
            for run in line.runs(where: { far($0) >= least * 2 / 3 }) {
                guard (0..<run.count).contains(where: { far((run.first + $0) % line.count) >= least }) else {
                    continue
                }
                let isAbrupt = (-2...run.count).contains { turn in
                    guard let from = line.station(run.first, movedBy: turn), let to = line.station(from, movedBy: 2)
                    else { return false }
                    return abs(across(to) - across(from)) >= options.stepMeters
                }
                if isAbrupt, run.count < line.count { doubt(run.count, from: run.first, isWider: isWider) }
            }
        }
    }

    /// Doubts the edge that makes the road too wide or too narrow over `count` stations: the one that is not
    /// where it would be carried on from either side. The other only when it is well off as well: with the
    /// first put right, the road may simply be that wide.
    private mutating func doubt(_ count: Int, from first: Int, isWider: Bool) {
        // The way out and back takes a few stations more. Carrying on from one of those would keep half the
        // bulge.
        let before = returning(from: first, by: -1, isWider)
        let after = returning(from: (first + count - 1) % line.count, by: 1, isWider)
        let stations = (-before..<count + after).compactMap { line.station(first, movedBy: $0) }
        var kept = isSure
        for station in stations {
            for side in [0, 1] { kept[side][station] = false }
        }
        let usual = [0, 1].map { carriedOn($0, over: kept) }
        let off = [0, 1].map { side in
            stations.map { (metres[side][$0] - usual[side][$0]) * (isWider ? 1 : -1) }
        }
        let worse = off[1].reduce(0, +) > off[0].reduce(0, +) ? 1 : 0
        // Beside a stretch in doubt nothing says that the road ought to be wider here.
        if !isWider {
            let beside = Int((options.smoothingMeters / line.step).rounded(.up))
            let ends = Array(-before - beside..<(-before)) + Array(count + after..<count + after + beside)
            guard ends.allSatisfy({ line.station(first, movedBy: $0).map { kept[worse][$0] } ?? true }) else { return }
        }
        for station in stations { isSure[worse][station] = false }
        // The other one only from where it goes off to where it is back.
        let other = off[1 - worse]
        let far = other.indices.filter { other[$0] > options.agreement / 2 }
        guard let from = far.first, let to = far.last,
            far.map({ other[$0] }).sorted()[far.count / 2] >= options.leastNarrower
        else { return }
        for turn in from...to { isSure[1 - worse][stations[turn]] = false }
    }

    /// How many stations on from one the road's width goes on coming back to the usual.
    private func returning(from station: Int, by way: Int, _ isWider: Bool) -> Int {
        let most = Int((options.widerColour / line.step).rounded())
        let sign = isWider ? 1.0 : -1
        var here = station
        for count in 0..<most {
            guard excess[here] * sign > 0, let next = line.station(here, movedBy: way),
                (across(here) - across(next)) * sign > options.sampleMeters / 2
            else { return count }
            here = next
        }
        return most
    }

    /// Doubts an edge that the laps together went well beyond: the car was there, so the tarmac was, and the photo has
    /// something else for its end. From where it goes off to where it is back. Laps whose GPS is poor contradict
    /// nothing.
    mutating func findEdgesInsideTheLaps() {
        guard lapsAreSound else { return }
        for side in [0, 1] {
            func inside(_ station: Int) -> Double { driven[side][station] - metres[side][station] }
            for run in line.runs(where: { inside($0) >= options.lapTolerance * 2 / 3 }) {
                let stations = (0..<run.count).map { (run.first + $0) % line.count }
                guard stations.contains(where: { inside($0) > options.lapTolerance }) else { continue }
                for station in stations {
                    isSure[side][station] = false
                    isContradicted[side][station] = true
                }
            }
        }
    }

    /// Joins doubts with next to nothing between them, which are one stretch for a person to look at.
    mutating func joinDoubts() {
        for side in [0, 1] {
            let before = isSure[side]
            for gap in line.runs(where: { before[$0] })
            where gap.count < line.count && Double(gap.count) * line.step <= options.smoothingMeters {
                guard line.station(gap.first, movedBy: -1) != nil, line.station(gap.first, movedBy: gap.count) != nil
                else { continue }
                for turn in 0..<gap.count { isSure[side][(gap.first + turn) % line.count] = false }
            }
        }
    }

    /// Finds, in a stretch in doubt that is too long to carry the edge across, where the photo and the laps have it at
    /// one place, for longer than an edge on its way from here to there is near it. With other tarmac before and after
    /// that is the road's own edge, doubted since the road is narrower there than what passes for it. Not in a shorter
    /// stretch: the end of a shadow may be where the laps went too, and across it is as good as known.
    mutating func findWhatTheLapsAgreeWith() {
        guard lapsAreSound else { return }
        for side in [0, 1] {
            var isNear = [Bool](repeating: false, count: line.count)
            for run in line.runs(where: { !isSure[side][$0] })
            where Double(run.count) * line.step > options.longestUncertain {
                for turn in 0..<run.count {
                    let station = (run.first + turn) % line.count
                    isNear[station] =
                        !isContradicted[side][station] && driven[side][station] > 0
                        && abs(metres[side][station] - driven[side][station]) <= options.agreement
                }
            }
            for run in line.runs(where: { isNear[$0] }) where Double(run.count) * line.step > options.smoothingMeters {
                for turn in 0..<run.count { isAgreed[side][(run.first + turn) % line.count] = true }
            }
        }
    }

    /// Across a stretch in doubt the edge carries on from the certain place before to the one after; never
    /// nearer the line than laps together drove, nor, but for that, so far that the road is too wide.
    ///
    /// Where that is where the photo has it, two ways of telling agree and there is nothing to look at: what
    /// is left in doubt begins and ends where they part. It carries on by way of where the photo and the laps agree, which
    /// is still to check. Nor is there over a few metres, where the way across
    /// is as good as known. It is something to look at all the same where the laps went well beyond what the photo has,
    /// and where only laps with poor GPS put the edge where it is.
    mutating func holdInUncertainStretches() {
        let found = metres
        let kept = [0, 1].map { side in line.points.indices.map { isSure[side][$0] || isAgreed[side][$0] } }
        let bridges = [0, 1].map { carriedOn($0, over: kept) }
        for side in [0, 1] {
            for index in line.points.indices where !isSure[side][index] {
                metres[side][index] = max(bridges[side][index], driven[side][index], options.nearestEdge)
            }
        }
        for index in line.points.indices {
            for side in [0, 1] where !isSure[side][index] {
                let room = widest - metres[1 - side][index]
                metres[side][index] = max(
                    min(metres[side][index], room), driven[side][index], options.nearestEdge)
            }
        }
        for side in [0, 1] {
            let before = isSure[side]
            for run in line.runs(where: { !before[$0] }) where run.count < line.count {
                let stations = (0..<run.count).map { (run.first + $0) % line.count }
                func staysInDoubt(_ station: Int) -> Bool {
                    isContradicted[side][station]
                        || !lapsAreSound && metres[side][station] <= driven[side][station]
                }
                func agrees(_ station: Int) -> Bool {
                    !staysInDoubt(station)
                        && abs(found[side][station] - metres[side][station]) <= options.agreement
                }
                let start = stations.firstIndex { !agrees($0) } ?? stations.count
                let end = stations.lastIndex { !agrees($0) } ?? start - 1
                let isShort =
                    Double(end - start + 1) * line.step <= options.smoothingMeters
                    && !stations.contains(where: staysInDoubt)
                for (turn, station) in stations.enumerated() where isShort || turn < start || turn > end {
                    isSure[side][station] = true
                }
            }
        }
    }

    /// Whether an edge in doubt is about where the laps went, along enough of these stations. Carried on across other
    /// tarmac to there, it is no further off than an estimate would be, which has only the laps to go by.
    private func isBorneOut(_ side: Int, _ stations: [Int]) -> Bool {
        guard lapsAreSound else { return false }
        let near = stations.filter {
            driven[side][$0] > 0 && metres[side][$0] - driven[side][$0] <= options.lapTolerance
        }
        return Double(near.count) >= options.leastBorneOut * Double(stations.count)
    }

    /// The edges, a step of the search smoothed out of them, with the longest stretches in doubt left out: but not
    /// where the laps contradict the photo, for they say where the edge is not and it is held outside them, nor where
    /// they bear out what stands there.
    func offsets() -> EdgeOffsets {
        let places = [0, 1].map { side -> [EdgeOffsets.Place] in
            var standing = isSure[side].map { $0 ? EdgeOffsets.Standing.known : .uncertain }
            // Held at the laps for a way is as good as measured, and splits what the photo leaves in doubt in two.
            var isHeld = [Bool](repeating: false, count: line.count)
            for run in line.runs(where: { !isSure[side][$0] && (isContradicted[side][$0] || isAgreed[side][$0]) })
            where Double(run.count) * line.step > options.smoothingMeters {
                for turn in 0..<run.count { isHeld[(run.first + turn) % line.count] = true }
            }
            for run in line.runs(where: { !isSure[side][$0] && !isHeld[$0] })
            where Double(run.count) * line.step > options.longestUncertain {
                let stations = (0..<run.count).map { (run.first + $0) % line.count }
                if isBorneOut(side, stations) { continue }
                for station in stations { standing[station] = .estimated }
            }
            // Smoothed, but not to inside where the laps went where it was held at them.
            let offsets = smoothed(metres[side]).enumerated().map { index, offset in
                isSure[side][index] ? offset : max(offset, min(metres[side][index], driven[side][index]))
            }
            return zip(offsets, standing).map(EdgeOffsets.Place.init(offset:standing:))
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
