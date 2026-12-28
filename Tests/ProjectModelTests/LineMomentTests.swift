import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: the moment whose picture stands beside a line while it is placed, and which place that is.
@Suite("When the car is at a line (#934)")
struct LineMomentTests {
    static let lapSeconds = 20.0

    /// Laps of a circle of 100 metres' radius, anticlockwise, ten samples a second: 31 m/s, 3 metres apart.
    static func drive(laps: Double = 3, radius: (Double) -> Double = { _ in 100 }) -> TelemetrySession {
        let times = Array(stride(from: 0, through: laps * lapSeconds, by: 0.1))
        let places = times.map { place(at: $0, radius: radius($0)) }
        return TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [
                Channel(role: .latitude, name: "lat", unit: .degrees, times: times, values: places.map(\.latitude)),
                Channel(role: .longitude, name: "lon", unit: .degrees, times: times, values: places.map(\.longitude)),
            ])
    }

    static func place(at time: Double, radius: Double = 100) -> GeoPoint {
        let angle = 2 * Double.pi * time / lapSeconds
        return GeoPoint(
            latitude: 45 + radius * sin(angle) / 110_540,
            longitude: 6 + radius * cos(angle) / (111_320 * cos(45 * Double.pi / 180)))
    }

    /// The line across the car's way `time` seconds into a lap.
    static func line(at time: Double, radius: Double = 100, turned: Double = 0) -> LapLineSpec {
        let place = place(at: time, radius: radius)
        // Anticlockwise the car heads north at the circle's east, and turns left from there.
        let heading = (turned - 360 * time / lapSeconds).truncatingRemainder(dividingBy: 360)
        return LapLineSpec(
            latitude: place.latitude, longitude: place.longitude, headingDegrees: heading < 0 ? heading + 360 : heading)
    }

    static func time(
        at line: LapLineSpec, in range: ClosedRange<Double> = 0...20, last: Double? = nil
    ) -> Double? {
        LineMoment.time(at: line, in: drive(), range: range, last: last)
    }

    static func crossings(
        of line: LapLineSpec, in drive: TelemetrySession, range: ClosedRange<Double>? = nil
    ) -> [LapDetector.Crossing] {
        guard let latitude = drive[.latitude], let longitude = drive[.longitude] else { return [] }
        return LapDetector.crossings(latitude: latitude, longitude: longitude, line: line.finishLine, in: range)
    }

    // MARK: - The moment

    @Test func aLinesMomentIsBetweenTheSamplesItIsBetween() throws {
        let first = try #require(Self.time(at: Self.line(at: 5.03)))
        #expect(abs(first - 5.03) < 0.005, "\(first)")
        // A metre on is another moment, although no sample is between the two.
        let further = try #require(Self.time(at: Self.line(at: 5.06)))
        #expect(abs(further - 5.06) < 0.005, "\(further)")
    }

    /// The best lap begins and ends at the line, so both its ends are as near: the picture stays at the one it is at.
    @Test func aLineAtBothEndsOfTheLapKeepsTheEndLastShown() throws {
        let lap = 2.0...22.0
        func shown(_ time: Double, last: Double?) throws -> Double {
            try #require(Self.time(at: Self.line(at: time), in: lap, last: last))
        }
        #expect(try abs(shown(2, last: nil) - 2) < 0.005)
        #expect(try abs(shown(2, last: 2.3) - 2) < 0.005)
        #expect(try abs(shown(2, last: 21.5) - 22) < 0.005)
        // Moved a metre on or back, it is crossed just outside the lap at one of the ends.
        #expect(try abs(shown(2.03, last: 22) - 22.03) < 0.005)
        #expect(try abs(shown(1.97, last: 2) - 1.97) < 0.005)
        // Half a lap from it there is one crossing in the lap, wherever the picture was.
        #expect(try abs(shown(12, last: 22) - 12) < 0.005)
        #expect(try abs(shown(12, last: 2) - 12) < 0.005)
    }

    /// The slider goes along the whole drive then, and every place comes by once a lap.
    @Test func withNoLapsItStaysOnTheLapLastShown() throws {
        let whole = 0.0...60.0
        var last = try #require(Self.time(at: Self.line(at: 5), in: whole))
        #expect(abs(last - 5) < 0.005)
        last = 44
        for step in 0..<10 {
            let time = 5 + Double(step) * 0.5
            last = try #require(Self.time(at: Self.line(at: time), in: whole, last: last))
            #expect(abs(last - (40 + time)) < 0.005, "\(last)")
        }
    }

    @Test func aPassTheOtherWayIsNotOne() {
        #expect(Self.time(at: Self.line(at: 5, turned: 180)) == nil)
        #expect(Self.time(at: Self.line(at: 5, turned: 40)) != nil, "within its tolerance")
    }

    @Test func aLineTheCarDoesNotComeToHasNoMoment() {
        #expect(Self.time(at: Self.line(at: 5, radius: 300)) == nil)
        // It comes to it, but not on the lap looked at.
        #expect(Self.time(at: Self.line(at: 15), in: 0...10) == nil)
        #expect(Self.time(at: Self.line(at: 5), in: 0...10) != nil)
        let still = TelemetrySession(info: SessionInfo(sourceFormat: "test"), channels: [])
        #expect(LineMoment.time(at: Self.line(at: 5), in: still, range: 0...20, last: nil) == nil)
    }

    /// A road beside the one the line is on, driven the same way: within the line's reach, and not the place.
    @Test func aPassWellToTheSideIsNotTakenForTheNearest() throws {
        let drive = Self.drive { $0 < 20 ? 100 : 120 }
        let line = Self.line(at: 5)
        #expect(
            Self.crossings(of: line, in: drive).count == 3)
        let time = try #require(LineMoment.time(at: line, in: drive, range: 0...60, last: 26))
        #expect(abs(time - 5) < 0.005, "\(time)")
    }

    /// With a range the crossings are those there are in it without one.
    @Test func crossingsInAStretchAreThoseOfTheWholeDrive() {
        let drive = Self.drive()
        for time in [0.0, 0.05, 5, 19.95] {
            let line = Self.line(at: time)
            let all = Self.crossings(of: line, in: drive)
            for range in [0.0...60, 4.99...25.01, 19.9...20.1, -5...0.01, 59.99...80, 70...80] {
                let some = Self.crossings(of: line, in: drive, range: range)
                #expect(some.filter { range.contains($0.time) } == all.filter { range.contains($0.time) }, "\(range)")
                #expect(some.count <= all.count && !all.isEmpty)
            }
        }
        // And no more than those: what is far from the range is not looked at.
        let line = Self.line(at: 5)
        #expect(Self.crossings(of: line, in: drive).count == 3)
        #expect(Self.crossings(of: line, in: drive, range: 70...80).isEmpty)
        #expect(Self.crossings(of: line, in: drive, range: 19.9...20.1).isEmpty)
        let second = Self.crossings(of: line, in: drive, range: 20...30)
        #expect(second.count == 1 && second.allSatisfy { abs($0.time - 25) < 0.005 })
    }

    /// A stretch may begin or end between two samples: a line crossed in that step is found.
    @Test func aLineAtTheStartOfTheStretchIsFound() {
        let whole = Self.drive()
        for time in [24.95, 25.05] {
            let line = Self.line(at: time)
            let some = Self.crossings(of: line, in: whole, range: time...30)
            #expect(some.count == 1 && some.allSatisfy { abs($0.time - time) < 0.005 }, "\(some)")
        }
    }

    /// The circle is driven to the left, so a wider one passes to the right of the line's middle.
    @Test func aCrossingSaysHowFarToTheRightItWas() throws {
        let line = Self.line(at: 5)
        for (radius, offset) in [(100.0, 0.0), (112, 12), (95, -5)] {
            let drive = Self.drive(laps: 1) { _ in radius }
            let crossing = try #require(Self.crossings(of: line, in: drive).first)
            #expect(abs(crossing.offsetMeters - offset) < 0.1, "\(radius): \(crossing.offsetMeters)")
        }
    }

    // MARK: - The place

    @Test func thePlaceIsTheOneTouchedLast() {
        let (a, b, c) = (Self.line(at: 1), Self.line(at: 2), Self.line(at: 3))
        let begun = SheetMarks(position: 0)
        func after(_ old: SheetMarks, showing: PicturedPlace, _ change: (inout SheetMarks) -> Void) -> PicturedPlace {
            var new = old
            change(&new)
            return new.place(since: old, showing: showing)
        }
        #expect(after(begun, showing: .dot) { $0.line = a } == .mark(.line))
        var marks = SheetMarks(position: 0, line: a, gates: [b, c])
        #expect(after(marks, showing: .mark(.line)) { $0.position = 4 } == .dot)
        #expect(after(marks, showing: .dot) { $0.gates[1] = a } == .mark(.gate(1)))
        #expect(after(marks, showing: .dot) { $0.gates.insert(a, at: 0) } == .mark(.gate(0)))
        #expect(after(marks, showing: .dot) { $0.gates.append(a) } == .mark(.gate(2)))
        // Space, or a click on one.
        #expect(after(marks, showing: .dot) { $0.selected = .gate(0) } == .mark(.gate(0)))
        marks.selected = .gate(0)
        #expect(after(marks, showing: .mark(.gate(0))) { $0.selected = .line } == .mark(.line))
    }

    /// What is gone has no picture, and what stays keeps it.
    @Test func aPlaceThatIsGoneIsLeft() {
        let (a, b, c) = (Self.line(at: 1), Self.line(at: 2), Self.line(at: 3))
        let marks = SheetMarks(position: 0, line: a, gates: [b, c], selected: .gate(1))
        var fewer = SheetMarks(position: 0, line: a, gates: [c], selected: .line)
        #expect(fewer.place(since: marks, showing: .mark(.gate(1))) == .mark(.line))
        #expect(fewer.place(since: marks, showing: .dot) == .dot)
        fewer.line = nil
        #expect(fewer.place(since: marks, showing: .mark(.gate(0))) == .dot)
        #expect(fewer.place(since: marks, showing: .mark(.line)) == .dot, "the file's laps have no line")
        // A lap divided another way: nobody touched a gate.
        let divided = SheetMarks(position: 0, line: a)
        #expect(marks.place(since: divided, showing: .mark(.line)) == .mark(.gate(1)), "the one chosen is new")
        #expect(
            SheetMarks(position: 0, line: a, gates: [b, c]).place(since: divided, showing: .mark(.line))
                == .mark(.line))
        #expect(divided.place(since: marks, showing: .mark(.gate(0))) == .mark(.line))
    }
}
