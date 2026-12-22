import CoreGraphics
import Foundation

@testable import RenderKit

/// A circuit made up for the corner-number tests (#945): a shape, driven for some laps at some
/// sampling, on a map of some size, with its corners' apexes and the boxes of their numbers.
/// Everything comes from the seed, so a map is the same on every run and every machine.
struct InventedCircuit {
    enum Shape: CaseIterable {
        /// A closed curve with bends either way.
        case rounded
        /// A long narrow loop: its two sides run side by side, a few line widths apart.
        case hairpin
        /// Two straights beside each other, joined well away from where they are nearest.
        case parallelStraights
        /// A lap that crosses its own line.
        case figureOfEight
    }

    var runs: [[CGPoint]]
    var apexes: [CGPoint]
    let sizes: [CGSize]
    let ticks: [CGRect]
    let frame: CGRect
    let lineHalfWidth: Double
    let gap: Double

    /// A map of `side` points of `shape`, `laps` laps of `pointsPerLap` points each, a little apart
    /// as laps are, with `corners` numbers drawn `labelScale` of the map high.
    init(
        shape: Shape, seed: UInt64, side: Double, laps: Int, pointsPerLap: Int, corners: Int,
        labelScale: Double = 0.09, lineWidth: Double = 3
    ) {
        var random = SeededGenerator(seed: seed)
        let outline = Self.outline(shape, using: &random)
        let turned = Double.random(in: 0..<(2 * .pi), using: &random)
        func place(_ at: Double) -> CGPoint {
            let p = Self.point(on: outline, at: at)
            return CGPoint(x: p.x * cos(turned) - p.y * sin(turned), y: p.x * sin(turned) + p.y * cos(turned))
        }
        // Fitted to the map as a Track Map fits a trace: the same scale both ways, a margin round it.
        let fitted = (0..<400).map { place(Double($0) / 400) }
        let xs = fitted.map(\.x)
        let ys = fitted.map(\.y)
        let (left, right) = (xs.min() ?? 0, xs.max() ?? 1)
        let (bottom, top) = (ys.min() ?? 0, ys.max() ?? 1)
        let scale = 0.8 * side / max(right - left, top - bottom)
        func onMap(_ p: CGPoint) -> CGPoint {
            CGPoint(
                x: side / 2 + (p.x - (left + right) / 2) * scale, y: side / 2 + (p.y - (bottom + top) / 2) * scale)
        }
        var trace: [CGPoint] = []
        for _ in 0..<laps {
            // Each lap a slightly different line, up to a hundredth of the map to one side.
            let wide = Double.random(in: 0...0.01, using: &random) * side
            let phase = Double.random(in: 0..<(2 * .pi), using: &random)
            for step in 0..<pointsPerLap {
                let at = Double(step) / Double(pointsPerLap)
                let p = onMap(place(at))
                trace.append(
                    CGPoint(
                        x: p.x + wide * cos(4 * .pi * at + phase), y: p.y + wide * sin(6 * .pi * at + phase)))
            }
        }
        runs = [trace]
        // Corners in order round the lap, now and then two close together.
        var positions = (0..<corners).map { _ in Double.random(in: 0..<1, using: &random) }
        for index in positions.indices.dropFirst() where Double.random(in: 0..<1, using: &random) < 0.25 {
            positions[index] = (positions[index - 1] + 0.012).truncatingRemainder(dividingBy: 1)
        }
        positions.sort()
        apexes = positions.map { onMap(place($0)) }
        let label = max(6, side * labelScale)
        sizes = positions.indices.map { index in
            let characters = index >= 9 ? 2 : 1 + Int.random(in: 0...1, using: &random)
            return CGSize(width: label * (0.2 + 0.55 * Double(characters)), height: label * 0.9)
        }
        ticks = [0.31, 0.68].map { at in
            let p = onMap(place(at))
            return CGRect(x: p.x + label * 0.3, y: p.y - label * 0.4, width: label * 1.3, height: label * 0.9)
        }
        frame = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 1, dy: 1)
        lineHalfWidth = lineWidth * max(0.5, side / 300) / 2
        gap = max(1.5, label * 0.15)
    }

    var placement: CornerLabelPlacement {
        CornerLabelPlacement(runs: runs, lineHalfWidth: lineHalfWidth, frame: frame, gap: gap)
    }

    /// The placement as it was before #945, which the one the app uses must match.
    var reference: ReferenceCornerLabelPlacement {
        ReferenceCornerLabelPlacement(runs: runs, lineHalfWidth: lineHalfWidth, frame: frame, gap: gap)
    }

    /// What a recording can do to a trace: breaks where the car left the circuit, a stretch with no
    /// fix, a car standing still, points that are not a number or are nowhere near the map, a point
    /// on its own — and an apex away from the line.
    mutating func spoil(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        var trace = runs.flatMap { $0 }
        func somewhere() -> Int { Int.random(in: 0..<trace.count, using: &random) }
        switch Int.random(in: 0..<8, using: &random) {
        case 0:
            let at = Int.random(in: 0..<trace.count / 2, using: &random)
            trace.removeSubrange(at..<at + trace.count / 4)
        case 1:
            let at = somewhere()
            trace.insert(contentsOf: Array(repeating: trace[at], count: 12), at: at)
        case 2:
            for _ in 0..<3 { trace[somewhere()] = CGPoint(x: Double.nan, y: .nan) }
        case 3:
            // Every other point lost over a stretch: each left there is on its own.
            let at = somewhere()
            for index in stride(from: at, to: min(at + trace.count / 3, trace.count), by: 2) {
                trace[index] = CGPoint(x: Double.nan, y: .nan)
            }
        case 4:
            trace[somewhere()] = CGPoint(x: 1.6 * frame.width, y: -0.5 * frame.height)
            trace[somewhere()] = CGPoint(x: 1e12, y: 5)
        case 5:
            trace[somewhere()] = CGPoint(x: Double.infinity, y: 5)
        default: break
        }
        // Up to three breaks, which can leave a run of a single point or of none.
        var breaks = (0..<Int.random(in: 0...3, using: &random)).map { _ in somewhere() }
        if let first = breaks.first, first + 1 < trace.count { breaks.append(first + 1) }
        breaks.sort()
        runs = zip([0] + breaks, breaks + [trace.count]).map { Array(trace[$0..<$1]) }
        if !apexes.isEmpty {
            let side = Double(frame.width)
            apexes[0] =
                [
                    CGPoint(x: side / 2, y: side / 2), CGPoint(x: -3 * side, y: side),
                    CGPoint(x: 9 * side, y: 9 * side), apexes[0], CGPoint(x: 1e9, y: 0),
                ][Int.random(in: 0..<5, using: &random)]
        }
    }

    /// The corners of a shape's outline, which `point(on:at:)` rounds.
    private static func outline(_ shape: Shape, using random: inout SeededGenerator) -> [CGPoint] {
        func jitter(_ by: Double) -> Double { Double.random(in: -by...by, using: &random) }
        switch shape {
        case .rounded:
            let count = Int.random(in: 8...16, using: &random)
            return (0..<count).map { index in
                let angle = 2 * .pi * Double(index) / Double(count)
                let radius = 1 + jitter(0.45)
                return CGPoint(x: radius * cos(angle), y: 0.8 * radius * sin(angle))
            }
        case .hairpin:
            let wide = Double.random(in: 0.04...0.2, using: &random)
            return [
                (0.0, 0.0), (0.4, jitter(0.02)), (0.8, jitter(0.02)), (1.2, 0), (1.6, 0), (2, 0), (2.05, wide / 2),
                (2, wide), (1.6, wide), (1.2, wide), (0.8, wide + jitter(0.02)), (0.4, wide), (0, wide),
                (-0.05, wide / 2),
            ].map { CGPoint(x: $0.0, y: $0.1) }
        case .parallelStraights:
            let apart = Double.random(in: 0.06...0.2, using: &random)
            return [
                (0.0, 0.0), (0.5, 0), (1, jitter(0.03)), (1.5, 0), (1.9, 0.1), (2, 0.5), (1.8, 0.9), (1.4, 0.8),
                (1.3, 0.4), (1.1, apart), (0.8, apart), (0.5, apart), (0.2, apart + 0.05), (0, 0.6), (-0.4, 0.5),
                (-0.4, 0.1),
            ].map { CGPoint(x: $0.0 + jitter(0.02), y: $0.1) }
        case .figureOfEight:
            return (0..<12).map { index in
                let angle = 2 * .pi * Double(index) / 12
                return CGPoint(x: sin(angle) + jitter(0.08), y: 0.7 * sin(2 * angle) + jitter(0.08))
            }
        }
    }

    /// A place on the closed curve through `outline` (Catmull–Rom), `at` from 0 round to 1.
    private static func point(on outline: [CGPoint], at: Double) -> CGPoint {
        let count = outline.count
        let along = at * Double(count)
        let index = Int(along)
        let t = along - Double(index)
        let p = (-1...2).map { outline[(index + $0 + count) % count] }
        func blend(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
        }
        return CGPoint(x: blend(p[0].x, p[1].x, p[2].x, p[3].x), y: blend(p[0].y, p[1].y, p[2].y, p[3].y))
    }
}

/// SplitMix64: the same numbers from the same seed, everywhere.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
