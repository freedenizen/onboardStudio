import Foundation
import TelemetryKit
import Testing

@testable import Importers

/// #1004: a RaceChrono session that was stopped after an outing and resumed for the next is one CSV
/// whose `fragment_id` counts the recordings, and it has the laps its `.rcz` archive has (#1002): the
/// lap being driven at the stop ends there, unfinished, and those either side are whole.
///
/// `.resumed/racechrono-v3-resumed.csv` is invented (`Scripts/make-resumed-csv-fixture.py`): two
/// recordings, three timed laps in each, an out-lap before them and a lap cut short after.
@Suite("A RaceChrono CSV of a resumed session (#1004)")
struct RaceChronoCSVResumedTests {
    /// What the lap column has after a resume. No real export has been seen, so every way it could be written that
    /// says where the line was crossed is read alike.
    enum AfterResume: CaseIterable {
        /// Nothing until the line is crossed, or still the number of the lap cut short; then the next number.
        case blank, lapBefore
        /// Nothing until the line is crossed, then the number of the lap cut short again, as that was never finished;
        /// or 1 again.
        case sameNumber, fromOne
    }

    static let resumedAt = 1_767_151_852.0

    static func fixture() throws -> String {
        try String(contentsOf: try Fixtures.url(".resumed/racechrono-v3-resumed.csv"), encoding: .utf8)
    }

    /// The fixture's text with each data row's fields, by the header's names, changed by `change`.
    static func rewritten(_ change: (_ time: Double, _ fields: inout [String]) -> Void) throws -> String {
        try fixture().components(separatedBy: "\n").map { line in
            var fields = line.components(separatedBy: ",")
            guard fields.count == 8, let time = Double(fields[0]) else { return line }
            change(time, &fields)
            return fields.joined(separator: ",")
        }.joined(separator: "\n")
    }

    static func text(_ after: AfterResume) throws -> String {
        try rewritten { time, fields in
            guard time >= resumedAt else { return }
            switch (after, Int(fields[2])) {
            case (.lapBefore, nil): fields[2] = "4"
            case (.sameNumber, let number?): fields[2] = String(number - 1)
            case (.fromOne, let number?): fields[2] = String(number - 4)
            default: break
            }
        }
    }

    /// The session `text` is read as, by the importer the app would pick.
    static func read(
        _ text: String, options: SessionBuilder.Options = SessionBuilder.Options()
    ) throws -> TelemetrySession {
        let url = FileManager.default.temporaryDirectory.appending(path: "resumed-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try text.write(to: url, atomically: true, encoding: .utf8)
        return try FormatDetector.importSession(at: url, options: options)
    }

    static func listed(_ laps: [Lap]) -> [String] {
        laps.map { lap in
            let seconds = lap.duration.map { String(format: "%.1f", $0) } ?? "?"
            return "\(lap.number): \(seconds) \(lap.isComplete ? "complete" : "partial")"
        }
    }

    static let asDriven = [
        "1: 12.0 complete", "2: 10.0 complete", "3: 10.4 complete", "4: 9.6 partial", "5: 11.0 complete",
        "6: 9.8 complete", "7: 10.2 complete", "8: 9.6 partial",
    ]

    @Test(arguments: AfterResume.allCases) func theLapAtTheStopEndsThere(after: AfterResume) throws {
        let session = try Self.read(try Self.text(after))
        #expect(Self.listed(session.laps) == Self.asDriven)
        #expect(LapDeltas.sessionBest(in: session)?.number == 6)
        // Lap 4 ends with the recording it was driven in, and lap 5 begins at the line.
        let origin = 1_767_150_000.0
        #expect(abs((session.laps.dropFirst(3).first?.end ?? 0) - (origin + 52)) < 0.001)
        #expect(abs((session.laps.dropFirst(4).first?.start ?? 0) - (Self.resumedAt + 10)) < 0.001)
    }

    /// Numbered from the resume itself, the way back to the line would be a run of its own: it began with the
    /// recording and not at the line, so it is no whole lap, and the timed ones keep their standing.
    @Test(arguments: [5, 1]) func aRunNumberedFromTheResumeIsPartial(first: Int) throws {
        let text = try Self.rewritten { time, fields in
            guard time >= Self.resumedAt else { return }
            fields[2] = String((Int(fields[2]) ?? 4) - 4 + first)
        }
        #expect(
            Self.listed(try Self.read(text).laps) == Self.asDriven.prefix(4) + [
                "5: 10.0 partial", "6: 11.0 complete", "7: 9.8 complete", "8: 10.2 complete", "9: 9.6 partial",
            ])
    }

    /// Whoever asks for a lap by its number, as a comparison or the best lap's row does, is given that one.
    @Test(arguments: AfterResume.allCases) func eachLapHasANumberOfItsOwn(after: AfterResume) throws {
        let session = try Self.read(try Self.text(after))
        #expect(Set(session.laps.map(\.number)).count == session.laps.count)
        let best = try #require(LapDeltas.sessionBest(in: session))
        #expect(session.laps.first { $0.number == best.number } == best && best.isComplete)
    }

    /// The number of the lap cut short on the way back and for the lap after it as well: nothing says where the line was
    /// crossed, so that lap cannot be told from the way back, and the others keep their standing.
    @Test func theSameNumberAllAlongSaysNothingOfTheLine() throws {
        let text = try Self.rewritten { time, fields in
            if time >= Self.resumedAt { fields[2] = String((Int(fields[2]) ?? 5) - 1) }
        }
        #expect(
            Self.listed(try Self.read(text).laps) == Self.asDriven.prefix(4) + [
                "5: 9.8 complete", "6: 10.2 complete", "7: 9.6 partial",
            ])
    }

    /// Three goes, of which each begins to count with the lap the last one left unfinished.
    @Test func eachStopMayGiveItsNumberAgain() throws {
        let lines = try Self.text(.sameNumber).components(separatedBy: "\n").filter { !$0.isEmpty }
        let first = try #require(lines.firstIndex { $0.hasPrefix("1767151852") })
        // The second go once more, an hour later: its laps 4 to 7 are 7 to 10 of the third.
        let third = lines[first...].map { line in
            var fields = line.components(separatedBy: ",")
            (fields[0], fields[1]) = (String(format: "%.3f", (Double(fields[0]) ?? 0) + 3600), "2")
            if let number = Int(fields[2]) { fields[2] = String(number + 3) }
            return fields.joined(separator: ",")
        }
        let laps = try Self.read((lines + third).joined(separator: "\n")).laps
        #expect(
            Self.listed(laps) == Self.asDriven + [
                "9: 11.0 complete", "10: 9.8 complete", "11: 10.2 complete", "12: 9.6 partial",
            ])
    }

    /// Resumed and stopped again in the paddock: that recording has no lap, whatever its lap column has, and the
    /// lap before it still ends at its own stop.
    @Test(arguments: ["", "4"]) func aRecordingWithNoLap(number: String) throws {
        let lines = try Self.fixture().components(separatedBy: "\n").map { line in
            line.replacing(/^(1767151\d+\.\d+),1,/) { "\($0.output.1),2," }
        }
        let first = try #require(lines.firstIndex { $0.hasPrefix("1767151852") })
        let paddock = (0..<20).map { "\(1_767_151_000 + $0).000,1,\(number),1000,1434,20.0010000,-30.0010000,0.000" }
        let text = (lines[..<first] + paddock + lines[first...]).joined(separator: "\n")
        #expect(Self.listed(try Self.read(text).laps) == Self.asDriven)
        // And with nothing after it: the lap column of the last recording still carries on.
        let stopped = (lines[..<first] + paddock).joined(separator: "\n")
        #expect(Self.listed(try Self.read(stopped).laps) == Self.asDriven.prefix(4) + [])
    }

    /// Trimmed to the first outing, the lap it ends in ends where the trim does.
    @Test func trimmedInsideTheFirstRecording() throws {
        var options = SessionBuilder.Options()
        options.trimEnd = 1_767_150_045
        #expect(
            Self.listed(try Self.read(try Self.fixture(), options: options).laps) == Self.asDriven.prefix(3) + [
                "4: 2.6 partial"
            ])
    }

    /// With a start/finish line the laps come from the positions, and stay within a recording as an archive's do.
    @Test func timedFromALine() throws {
        var options = SessionBuilder.Options()
        // The top of the oval, crossed heading east.
        options.finishLine = FinishLine(
            latitude: 20 + 300 / (2 * Double.pi) / 111_320, longitude: -30, headingDegrees: 90, halfWidthMeters: 15)
        let laps = try Self.read(try Self.fixture(), options: options).laps
        #expect(laps.map(\.number) == Array(0...8))
        #expect(laps.filter(\.isComplete).map(\.number) == [1, 2, 3, 5, 6, 7])
        #expect(laps.allSatisfy { ($0.duration ?? 0) < 13 })
    }

    @Test func theRecordingsAreCountedByFragment() throws {
        let table = try RaceChronoCSVImporter().importFile(at: try Fixtures.url(".resumed/racechrono-v3-resumed.csv"))
        #expect(table.recordings.map(\.lowerBound) == [1_767_150_000, 1_767_151_852])
        #expect(table.recordings.map(\.upperBound) == [1_767_150_052, 1_767_151_902.6])
        // One go is no list of recordings, and a mangled column is no crash.
        for name in ["racechrono-v3.csv", "racechrono-v2.csv", "racechrono-v3-canbus.csv"] {
            #expect(try RaceChronoCSVImporter().importFile(at: try Fixtures.url(name)).recordings.isEmpty)
        }
        #expect(
            RaceChronoCSVImporter.recordings(of: [nil, 0, .nan, nil, 1, 1], times: [0, 1, 2, .nan, 4, 3]) == [
                1...1, 4...4,
            ])
        #expect(RaceChronoCSVImporter.recordings(of: [], times: [0, 1]).isEmpty)
    }

    /// Format 2 has the same column under another name.
    @Test func format2IsReadAlike() throws {
        let lines = try Self.fixture().components(separatedBy: "\n")
        let header = try #require(lines.firstIndex { $0.hasPrefix("timestamp") })
        let names =
            "Time (s),Session fragment #,Lap #,Elapsed time (s),Distance (m),Latitude (deg) *gps,"
            + "Longitude (deg) *gps,Speed (m/s) *gps"
        let text = (lines[..<header].map { $0 == "Format,3" ? "Format,2" : $0 } + [names] + lines[(header + 3)...])
            .joined(separator: "\n")
        #expect(Self.listed(try Self.read(text).laps) == Self.asDriven)
    }

    /// A project saved before keeps the laps its timers, deltas and stat cards have always shown.
    @Test(arguments: AfterResume.allCases) func asAnEarlierBuildReadIt(after: AfterResume) throws {
        var options = SessionBuilder.Options()
        options.legacyLapsAcrossStops = true
        let session = try Self.read(try Self.text(after), options: options)
        #expect(session.laps.count == (after == .sameNumber ? 7 : 8))
        #expect(session.laps.filter(\.isComplete).map(\.number) == [4])
        #expect(LapDeltas.sessionBest(in: session)?.number == 4)
    }
}
