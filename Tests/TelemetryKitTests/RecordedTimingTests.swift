import Foundation
import Testing

@testable import TelemetryKit

/// #935: however the Logbook resamples and smooths a session, its laps, runs and sectors are timed on the
/// positions as recorded, and take what they took. The circuit is invented: two straights joined by hairpins of
/// ten metres' radius, where a moving average cuts the corner by more than a narrow line is wide.
@Suite("Lap times stay what they were recorded as (#935)")
struct RecordedTimingTests {
    static let track = SyntheticTrack.Geometry(straight: 400, radius: 10)
    static let laps = 6
    static let hertz = 10.0

    static func coordinate(x: Double, y: Double) -> (latitude: Double, longitude: Double) {
        let origin = SyntheticTrack.origin
        return (origin.latitude + y / 110_540, origin.longitude + x / (111_320 * cos(origin.latitude * .pi / 180)))
    }

    /// The speed `into` a lap: slow in the hairpins, and each lap a little slower than the last.
    static func speed(_ into: Double, lap: Int) -> Double {
        let toBend = [track.firstBend, track.secondBend].map { bend in
            bend.contains(into) ? 0 : min(abs(into - bend.lowerBound), abs(into - bend.upperBound))
        }
        return min(10 + (toBend.min() ?? 0) * 0.2, 42) * (1 - Double(lap) * 0.004)
    }

    /// The drive, from a point 30 m before the line; `distance` gives the logger a distance of its own.
    static func table(speed logged: Bool = true, distance: Bool = false) -> RawTable {
        var travelled = track.lapLength - 30
        var times: [Double] = []
        var (lat, lon): ([Double?], [Double?]) = ([], [])
        var (speeds, far): ([Double?], [Double?]) = ([], [])
        var time = 0.0
        while travelled < track.lapLength * Double(laps + 1) + 100 {
            let point = SyntheticTrack.point(at: travelled, geometry: track)
            let place = Self.coordinate(x: point.x, y: point.y)
            let now = speed(
                travelled.truncatingRemainder(dividingBy: track.lapLength), lap: Int(travelled / track.lapLength))
            times.append(time)
            lat.append(place.latitude)
            lon.append(place.longitude)
            speeds.append(now)
            far.append(travelled)
            travelled += now / hertz
            time += 1 / hertz
        }
        var columns = [
            RawColumn(name: "lat", unit: .degrees, suggestedRole: .latitude, values: lat),
            RawColumn(name: "lon", unit: .degrees, suggestedRole: .longitude, values: lon),
        ]
        if logged { columns.append(.init(name: "v", unit: .metersPerSecond, suggestedRole: .speed, values: speeds)) }
        if distance { columns.append(.init(name: "d", unit: .meters, suggestedRole: .distance, values: far)) }
        return RawTable(info: SessionInfo(sourceFormat: "test"), times: times, columns: columns)
    }

    /// A line across the track `into` a lap, crossed the way the lap runs.
    static func line(_ into: Double, halfWidth: Double) -> FinishLine {
        func place(_ metres: Double) -> (latitude: Double, longitude: Double) {
            let point = SyntheticTrack.point(at: metres, geometry: track)
            return Self.coordinate(x: point.x, y: point.y)
        }
        let (here, next) = (place(into), place(into + 1))
        return FinishLine(
            latitude: here.latitude, longitude: here.longitude,
            headingDegrees: DerivedChannels.bearing(
                lat1: here.latitude, lon1: here.longitude, lat2: next.latitude, lon2: next.longitude),
            halfWidthMeters: halfWidth)
    }

    static let apex = (track.firstBend.lowerBound + track.firstBend.upperBound) / 2
    static let narrow = line(apex, halfWidth: 2)

    static func options(
        line: FinishLine = narrow, sectors: SectorMode = .equalDistance(count: 3), hertz: Double? = nil,
        smoothing: Double = 0
    ) -> SessionBuilder.Options {
        var options = SessionBuilder.Options(
            resampleHertz: hertz, smoothingSeconds: smoothing, finishLine: line, sectorMode: sectors)
        options.positionsAsRecorded = true
        return options
    }

    static let worked: [(hertz: Double?, smoothing: Double)] = [(nil, 3), (nil, 0.5), (4, 0), (7, 0), (50, 0), (7, 3)]

    // MARK: - Laps and sectors

    @Test(arguments: [false, true]) func neitherSmoothingNorResamplingMovesALapOrASector(distance: Bool) throws {
        let table = Self.table(distance: distance)
        let gates = SectorMode.manual(lines: [Self.line(330, halfWidth: 5), Self.line(620, halfWidth: 5)])
        for line in [Self.narrow, Self.line(0, halfWidth: 20)] {
            for sectors in [SectorMode.equalDistance(count: 3), .cornerAware(count: 3), gates] {
                let plain = SessionBuilder.build(table, options: Self.options(line: line, sectors: sectors))
                try #require(plain.laps.filter(\.isComplete).count >= Self.laps - 1)
                try #require(plain.sectors?.count == 3 && plain.sectors?.theoreticalLapTime != nil)
                let rolling = try #require(RollingLap.fastestWindow(in: plain))
                for (hertz, smoothing) in Self.worked {
                    let session = SessionBuilder.build(
                        table, options: Self.options(line: line, sectors: sectors, hertz: hertz, smoothing: smoothing))
                    let what = Comment(rawValue: "\(hertz ?? 0) Hz, \(smoothing) s")
                    #expect(session.laps == plain.laps, what)
                    #expect(session.sectors == plain.sectors, what)
                    #expect(RollingLap.fastestWindow(in: session) == rolling, what)
                    // And it was worked on: that is what the driver asked for.
                    #expect(session[.speed]?.values != plain[.speed]?.values, what)
                    #expect(session.recorded != nil && !session.positionsWorkedOn)
                }
            }
        }
    }

    /// The case that lost every lap: as a video reads it, whose positions are smoothed with the rest.
    @Test func aNarrowLineInASlowCornerStillGivesItsLaps() {
        let table = Self.table()
        var options = Self.options(smoothing: 3)
        #expect(SessionBuilder.build(table, options: options).laps.filter(\.isComplete).count == Self.laps - 1)
        options.positionsAsRecorded = false
        let cut = SessionBuilder.build(table, options: options)
        #expect(cut.laps.filter(\.isComplete).isEmpty && cut.positionsWorkedOn)
    }

    /// A line moved in Start/Finish and Sectors… is tried on the session already read.
    @Test func aLineTriedOnTheSessionReadGivesWhatReadingWithItGives() {
        let table = Self.table()
        let other = Self.line(500, halfWidth: 10)
        let read = SessionBuilder.build(table, options: Self.options(line: other, hertz: 7, smoothing: 3))
        let tried = LapDetector.detect(
            in: SessionBuilder.build(table, options: Self.options(hertz: 7, smoothing: 3)), line: other)
        #expect(tried == read.laps && tried.count == Self.laps + 1)
    }

    /// `table` with a speed that goes on after the positions ended, which says when the recording did.
    static func outlasted(_ table: RawTable) -> RawTable {
        var table = table
        table.times.append((table.times.last ?? 0) + 0.95)
        table.columns = table.columns.map { column in
            var column = column
            column.values.append(column.name == "v" ? 30 : nil)
            return column
        }
        return table
    }

    /// The last lap by a line goes on to the end of the recording, which a resampled speed ends short of.
    @Test func theLastLapEndsWhereTheRecordingDid() {
        let table = Self.outlasted(Self.table())
        let read = SessionBuilder.build(table, options: Self.options(hertz: 4, smoothing: 1))
        #expect(read.laps.last?.end == table.times.last && read.timeRange?.upperBound != table.times.last)
        #expect(read.laps == SessionBuilder.build(table, options: Self.options()).laps)
        #expect(LapDetector.detect(in: read, line: Self.narrow).last?.end == table.times.last)
    }

    @Test func theLapsAFileCountedItselfAreItsOwn() {
        var table = Self.outlasted(Self.table())
        table.lapMarkers = [RawLapMarker(number: 1, time: 40), RawLapMarker(number: 2, time: 75.5)]
        var options = Self.options(hertz: 4, smoothing: 1)
        options.finishLine = nil
        let read = SessionBuilder.build(table, options: options)
        (options.resampleHertz, options.smoothingSeconds) = (nil, 0)
        let plain = SessionBuilder.build(table, options: options)
        #expect(read.laps == plain.laps && read.laps.last?.end == table.times.last)
        #expect(read.timeRange != plain.timeRange, "a resampled channel ends up to a sample early")
    }

    // MARK: - Runs

    /// Where a car stood is in its speed, and a long average takes the stop out of it.
    @Test func aStopBetweenTwoRunsIsFoundHoweverTheSpeedIsSmoothed() {
        // Twice 2.6 s standing, then 300 m at 20 m/s.
        let steps = (0..<352).map { $0 % 176 }
        let places = steps.map { Self.coordinate(x: Double(max($0 - 26, 0)) * 2, y: 0) }
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: steps.indices.map { Double($0) / 10 },
            columns: [
                RawColumn(name: "lat", unit: .degrees, suggestedRole: .latitude, values: places.map(\.latitude)),
                RawColumn(name: "lon", unit: .degrees, suggestedRole: .longitude, values: places.map(\.longitude)),
                RawColumn(
                    name: "v", unit: .metersPerSecond, suggestedRole: .speed, values: steps.map { $0 < 26 ? 0 : 20 }),
            ])
        func line(_ x: Double) -> FinishLine {
            let place = Self.coordinate(x: x, y: 0)
            return FinishLine(
                latitude: place.latitude, longitude: place.longitude, headingDegrees: 90, halfWidthMeters: 10)
        }
        func runs(_ smoothing: Double, asRecorded: Bool, hertz: Double? = nil, of table: RawTable = table) -> [Lap] {
            var options = SessionBuilder.Options(
                resampleHertz: hertz, smoothingSeconds: smoothing, finishLine: line(20), runFinishLine: line(250))
            options.positionsAsRecorded = asRecorded
            return SessionBuilder.build(table, options: options).laps
        }
        let plain = runs(0, asRecorded: false)
        #expect(plain.listed.filter(\.isComplete).count == 2)
        #expect(runs(3, asRecorded: true) == plain && runs(3, asRecorded: false) != plain)
        // What comes after the last run goes on to the end of the recording.
        let longer = Self.outlasted(table)
        let all = runs(0, asRecorded: true, of: longer)
        #expect(all.last?.end == longer.times.last && runs(1, asRecorded: true, hertz: 4, of: longer) == all)
        // A file without a speed, and none wanted from its positions: the stop is still where it was.
        var silent = table
        silent.columns.removeLast()
        var options = SessionBuilder.Options(finishLine: line(20), runFinishLine: line(250))
        options.positionsAsRecorded = true
        let derived = SessionBuilder.build(silent, options: options)
        options.deriveSpeedFromPosition = false
        let without = SessionBuilder.build(silent, options: options)
        #expect(derived.laps.listed.filter(\.isComplete).count == 2)
        #expect(without.laps == derived.laps && without[.speed] == nil)
    }

    // MARK: - What does follow

    /// A file without a speed: it is worked out from the positions, and then resampled and smoothed itself.
    @Test func aSpeedWorkedOutFromThePositionsIsSmoothedTheSame() throws {
        let table = Self.table(speed: false)
        let plain = try #require(SessionBuilder.build(table, options: Self.options())[.speed])
        let read = SessionBuilder.build(table, options: Self.options(hertz: 20, smoothing: 1))
        let smoothed = try #require(read[.speed])
        #expect(read.isDerivedFromPositions(.speed))
        #expect(smoothed == Resampler.smooth(Resampler.resample(plain, hertz: 20), windowSeconds: 1))
        #expect(try #require(smoothed.minValue) > #require(plain.minValue))
        #expect(
            try #require(read[.heading]?.values)
                != SessionBuilder.build(table, options: Self.options())[.heading]?.values)
    }

    /// Nothing asked for: the file is read as it always was, whichever way that is said.
    @Test func withNeitherItIsReadAsItWas() {
        for table in [Self.table(), Self.table(speed: false, distance: true)] {
            var options = Self.options()
            let new = SessionBuilder.build(table, options: options)
            options.positionsAsRecorded = false
            let old = SessionBuilder.build(table, options: options)
            #expect(new.channels == old.channels && new.laps == old.laps && new.sectors == old.sectors)
            #expect(new.gpsQuality == old.gpsQuality && new.recorded == nil && !old.positionsWorkedOn)
        }
    }

    // MARK: - The GPS's rating

    /// A logger's satellites and HDOP are found by their names, which a calculated field can have too.
    @Test func aCalculatedFieldIsNotTakenForWhatTheReceiverSaid() {
        var table = Self.table()
        func column(_ name: String, _ value: Double) -> RawColumn {
            RawColumn(name: name, suggestedRole: .aux(name), values: table.times.map { _ in value })
        }
        let fields = [
            CalculatedField(name: "satellites", expression: "speed * 0 + 3"),
            CalculatedField(name: "hdop", expression: "speed * 0 + 9"),
        ]
        var options = Self.options()
        let without = SessionBuilder.build(table, options: options).gpsQuality
        options.calculatedFields = fields
        let with = SessionBuilder.build(table, options: options)
        #expect(with.gpsQuality == without && without?.satellites == nil && with[.aux("satellites")] != nil)
        // Nor does one that stands in for the file's column in the channels.
        table.columns += [column("satellites", 14), column("hdop", 0.7)]
        #expect(SessionBuilder.build(table, options: options).gpsQuality?.satellites == 14)
        #expect(SessionBuilder.build(table, options: options).gpsQuality?.hdop == 0.7)
        // A video is rated as it always was, so a saved one is not another for it.
        options.positionsAsRecorded = false
        #expect(SessionBuilder.build(Self.table(), options: options).gpsQuality?.satellites == 3)
    }
}
