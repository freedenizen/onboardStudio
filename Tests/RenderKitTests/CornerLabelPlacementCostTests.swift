import CoreGraphics
import Foundation
import Testing

@testable import RenderKit

/// #945: placing the numbers costs about what drawing the line does, and puts every one of them
/// where it was put before.
@Suite("Corner number placement cost (#945)")
struct CornerLabelPlacementCostTests {
    /// The sizes a map is drawn at, from a small one in a corner of a frame to one that fills it.
    static let sides: [Double] = [120, 200, 300, 600, 1080]

    /// An invented map for each number: every shape, every size, one lap to four.
    static func map(_ number: Int, spoiled: Bool = false) -> InventedCircuit {
        let shapes = InventedCircuit.Shape.allCases
        var random = SeededGenerator(seed: UInt64(number) &* 7919 &+ (spoiled ? 1 : 0))
        var map = InventedCircuit(
            shape: shapes[number % shapes.count], seed: UInt64(number), side: sides[number / 4 % sides.count],
            laps: [1, 1, 2, 4][number / 20 % 4], pointsPerLap: Int.random(in: 30...90, using: &random),
            corners: Int.random(in: 3...8, using: &random),
            labelScale: [0.05, 0.09, 0.14].randomElement(using: &random) ?? 0.09,
            lineWidth: [1.0, 3, 8].randomElement(using: &random) ?? 3)
        if spoiled { map.spoil(seed: UInt64(number)) }
        return map
    }

    /// The same rectangle to the last bit; two that are not a number are the same.
    static func identical(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        func bits(_ rect: CGRect) -> [UInt64] {
            [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].map {
                $0.isNaN ? .max : Double($0).bitPattern
            }
        }
        return a.count == b.count && zip(a, b).allSatisfy { bits($0) == bits($1) }
    }

    /// Both ways of placing the numbers of `map`, held against the placement before #945: one clear
    /// of the sector ticks and the other without them, turn about.
    static func check(_ number: Int, spoiled: Bool = false) {
        let map = map(number, spoiled: spoiled)
        let (now, before) = (map.placement, map.reference)
        let ticks = number / 2 % 2 == 0
        #expect(
            identical(
                now.place(apexes: map.apexes, sizes: map.sizes, obstacles: ticks ? map.ticks : []),
                before.place(apexes: map.apexes, sizes: map.sizes, obstacles: ticks ? map.ticks : [])),
            "Map \(number): a number moved")
        #expect(
            identical(
                now.placeInTurnOrder(apexes: map.apexes, sizes: map.sizes, obstacles: ticks ? [] : map.ticks),
                before.placeInTurnOrder(apexes: map.apexes, sizes: map.sizes, obstacles: ticks ? [] : map.ticks)),
            "Map \(number): a number placed in turn order moved")
    }

    /// 240 maps, twenty to a case so they run side by side.
    @Test(arguments: 0..<12)
    func everyNumberIsWhereItWas(batch: Int) {
        for number in (batch * 20)..<(batch * 20 + 20) { Self.check(number) }
    }

    /// The same of 80 traces with what a recording does to them: breaks, points with no place.
    @Test(arguments: 0..<4)
    func everyNumberIsWhereItWasOnASpoiledTrace(batch: Int) {
        for number in (batch * 20)..<(batch * 20 + 20) {
            Self.check(number, spoiled: true)
        }
    }

    /// The maps above are worth holding only while some of them place their numbers a second time,
    /// by their own bends (#862).
    @Test func someOfTheMapsPlaceTheirNumbersTwice() {
        let again = (0..<60).map { Self.map($0) }.filter { map in
            map.placement.place(apexes: map.apexes, sizes: map.sizes)
                != map.placement.placeInTurnOrder(apexes: map.apexes, sizes: map.sizes)
        }
        #expect(again.count >= 10, "Only \(again.count) of 60")
    }

    /// A stretch farther from an apex than its number is looked for has never moved the number, even
    /// where the box reaches out to it: this one, with everything nearer taken, is written across it.
    @Test func aStretchOutOfReachIsStillPassedOver() throws {
        let apex = CGPoint(x: 200, y: 190)
        let far = [CGPoint(x: 100, y: 134), CGPoint(x: 300, y: 134)]
        let runs = [[CGPoint(x: 195, y: 190), apex, CGPoint(x: 205, y: 190)], far]
        let frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        let size = CGSize(width: 10, height: 10)
        let taken = CGRect(x: apex.x - 44, y: apex.y - 44, width: 88, height: 88)
        let boxes = CornerLabelPlacement(runs: runs, lineHalfWidth: 1.5, frame: frame, gap: 2)
            .placeInTurnOrder(apexes: [apex], sizes: [size], obstacles: [taken])
        let before = ReferenceCornerLabelPlacement(runs: runs, lineHalfWidth: 1.5, frame: frame, gap: 2)
            .placeInTurnOrder(apexes: [apex], sizes: [size], obstacles: [taken])
        #expect(Self.identical(boxes, before))
        let box = try #require(before.first)
        #expect(CornerLabelPlacement.distance(from: far[0], to: far[1], box: box) == 0, "\(box) is clear of it")
    }

    /// What a bend holds and clears, of boxes all over the map and off it, not only the places a
    /// placement happens to try.
    @Test(arguments: [false, true])
    func aBendAnswersAsItDid(spoiled: Bool) {
        for number in 0..<20 {
            let map = Self.map(number, spoiled: spoiled)
            var random = SeededGenerator(seed: UInt64(number))
            let (now, before) = (map.placement, map.reference)
            let line = now.indexedLine()
            let lineBefore = ReferenceCornerLabelPlacement.Line(
                runs: map.runs, closing: 2 * map.lineHalfWidth + map.gap)
            for (apex, size) in zip(map.apexes, map.sizes) {
                let (out, outBefore) = (now.outside(of: apex), before.outside(of: apex))
                #expect(
                    Self.identical(
                        [CGRect(origin: out ?? .zero, size: .zero)], [CGRect(origin: outBefore ?? .zero, size: .zero)]),
                    "Map \(number), \(apex)")
                let bend = now.bend(at: apex, size: size, on: line)
                let bendBefore = before.bend(at: apex, size: size, on: lineBefore)
                for (x, width) in [(-Double.infinity, Double.infinity), (0, .infinity), (.nan, 10)] {
                    let box = CGRect(x: x, y: Double(apex.y), width: width, height: 10)
                    #expect(bend.holds(box) == bendBefore.holds(box), "Map \(number), \(apex), \(box)")
                }
                for _ in 0..<12 {
                    let side = Double(map.frame.width)
                    let reach = -0.5 * side...1.5 * side
                    let box = CGRect(
                        origin: CGPoint(
                            x: Double.random(in: reach, using: &random), y: Double.random(in: reach, using: &random)),
                        size: size)
                    #expect(bend.holds(box) == bendBefore.holds(box), "Map \(number), \(apex), \(box)")
                    #expect(
                        bend.clears(box, by: map.lineHalfWidth) == bendBefore.clears(box, by: map.lineHalfWidth),
                        "Map \(number), \(apex), \(box)")
                    #expect(now.clearance(of: box) == before.clearance(of: box), "Map \(number), \(box)")
                }
            }
        }
    }

    /// An apex that did not project stopped the placement before; every number still has its box.
    @Test func anApexWithNoPlaceIsPassedOver() {
        let map = Self.map(0)
        let apexes = [CGPoint(x: Double.nan, y: .nan)] + map.apexes
        let boxes = map.placement.place(apexes: apexes, sizes: [map.sizes[0]] + map.sizes)
        #expect(boxes.count == apexes.count)
    }

    /// The work, not the time: the same circuit with ten times the points to a lap is a line drawn
    /// in the same place, and finding room beside it may not cost ten times as much. Counted, so a
    /// slow machine does not fail it.
    @Test(arguments: InventedCircuit.Shape.allCases, [1, 6])
    func theWorkDoesNotGrowWithTheSampling(shape: InventedCircuit.Shape, laps: Int) {
        func work(pointsPerLap: Int) -> Int {
            let map = InventedCircuit(
                shape: shape, seed: 7, side: 600, laps: laps, pointsPerLap: pointsPerLap, corners: 17)
            let placement = map.placement
            let line = placement.indexedLine()
            _ = placement.place(apexes: map.apexes, sizes: map.sizes, obstacles: map.ticks, on: line)
            return line.work.measured
        }
        let (once, tenfold) = (work(pointsPerLap: 1200), work(pointsPerLap: 12_000))
        #expect(once > 0)
        #expect(tenfold < 5 * once, "\(once) measured at 1,200 points a lap, \(tenfold) at 12,000")
    }
}
