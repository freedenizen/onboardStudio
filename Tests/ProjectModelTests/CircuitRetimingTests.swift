import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #934: which sessions a circuit's start/finish line reaches when it is placed or moved, and which are behind it.
@Suite("Which sessions a circuit's line reaches (#934)")
struct CircuitRetimingTests {
    static let old = LapLineSpec(latitude: 50, longitude: 6, headingDegrees: 90)
    static let new = LapLineSpec(latitude: 50.01, longitude: 6.01, headingDegrees: 180)
    static let clubs = LapLineSpec(latitude: 50.02, longitude: 6.02)
    static let gates = SectorSpec(mode: .manual, lines: [clubs])

    static func entry(
        _ timing: SessionTiming?, laps: Int = 3, configuration: String? = nil, circuit: String? = "Q1"
    ) -> LogbookEntry {
        var entry = LogbookEntry(
            file: .init(path: "/a.csv", contentHash: UUID().uuidString, byteCount: 1, importerID: "generic"),
            circuitID: circuit, laps: (0..<laps).map { .init(number: $0 + 1, seconds: 90, isComplete: true) })
        entry.configuration = configuration
        entry.lapTiming = timing
        entry.lapMeasurement = LogbookEntry.lapMeasurement
        return entry
    }

    static func retiming(
        _ entries: [LogbookEntry], moving key: String = "Q1", to line: LapLineSpec = new,
        kept: [String: LapLineSpec] = ["Q1": old], besides: UUID? = nil
    ) -> CircuitRetiming {
        CircuitRetiming(of: entries, besides: besides, moving: key, to: line) { kept[$0] }
    }

    @Test func thoseTimedByTheCircuitsLineAreTimedAgainAndNoOthers() {
        let (own, file) = (Self.entry(.own(Self.clubs)), Self.entry(.file()))
        let (timed, itself) = (Self.entry(.circuit(Self.old)), Self.entry(.circuit(Self.old)))
        let (untimed, unknown) = (Self.entry(nil, laps: 0), Self.entry(nil))
        let elsewhere = Self.entry(.circuit(Self.old), circuit: "Q2")
        let nowhere = Self.entry(.own(Self.old), circuit: nil)
        var runs = Self.entry(nil)
        runs.runLines = RunLines(start: Self.old, finish: Self.clubs)
        let found = Self.retiming(
            [own, file, timed, itself, untimed, unknown, elsewhere, nowhere, runs], besides: itself.id)
        #expect(found.again == [timed.id] && found.untimed == [untimed.id] && found.unknown == [unknown.id])
        #expect(found.keepingFileLaps == 1 && found.keepingOwnLine == 1 && found.due == [timed.id, untimed.id])
        // Placed where it is: nobody's laps change.
        #expect(Self.retiming([own, file, timed, unknown], to: Self.old) == CircuitRetiming())
    }

    /// The usual layout's line is that of every configuration with none of its own, whatever each has noted; a
    /// configuration's is its own sessions' alone.
    @Test func aLineReachesTheConfigurationsThatGoByIt() {
        let usual = Self.entry(.circuit(Self.old))
        let lent = Self.entry(.circuit(Self.old), configuration: "Short")
        let club = Self.entry(.circuit(Self.clubs, configuration: "Club"), configuration: "Club")
        let kept = ["Q1": Self.old, CircuitKey.make("Q1", configuration: "Club"): Self.clubs]
        #expect(Self.retiming([usual, lent, club], kept: kept).due == [usual.id, lent.id])
        let toClub = CircuitKey.make("Q1", configuration: "Club")
        #expect(Self.retiming([usual, lent, club], moving: toClub, kept: kept).due == [club.id])
        // The first line of a configuration that went by the usual layout's.
        let toShort = CircuitKey.make("Q1", configuration: "Short")
        #expect(Self.retiming([usual, lent, club], moving: toShort, kept: kept).due == [lent.id])
    }

    /// How many first crossings are left out is each session's own, and moves no line.
    @Test func aCountOfCrossingsMakesNoSessionDue() {
        let three = Self.entry(.circuit(Self.old.leavingOut(3)))
        #expect(Self.retiming([three], to: Self.old.leavingOut(1)) == CircuitRetiming())
        #expect(Self.retiming([three]).due == [three.id])
        // One left behind, that the line comes back to.
        let behind = Self.entry(.circuit(Self.new.leavingOut(2)))
        #expect(Self.retiming([behind]).due.isEmpty)
        #expect(TimingsBehind(in: [three], definitions: [Self.definition(Self.old)]).line.isEmpty)
    }

    @Test func aCircuitsFirstLineIsTriedOnWhatNothingTimes() {
        let (untimed, file) = (Self.entry(nil, laps: 0), Self.entry(.file()))
        let found = Self.retiming([untimed, file], kept: [:])
        #expect(found.due == [untimed.id] && found.keepingFileLaps == 1)
        #expect(found.words() == "Also times 1 other session here; 1 keeps its file's laps.")
    }

    @Test func whatDoneWillDoIsSaid() {
        var found = CircuitRetiming()
        #expect(found.words() == "No other session here is timed again.")
        found.again = (0..<5).map { _ in UUID() }
        found.keepingFileLaps = 5
        #expect(
            found.words(missing: 1)
                == "Also times 4 other sessions here again; 5 keep their file's laps; 1 keeps its laps, as its file is "
                + "not there.")
        found = CircuitRetiming()
        found.again = [UUID()]
        found.keepingOwnLine = 2
        found.unknown = [UUID(), UUID()]
        #expect(
            found.words()
                == "Also times 1 other session here again; 2 keep lines of their own; 2 keep their laps, as nothing "
                + "says what timed them.")
        #expect(found.words(missing: 1).hasPrefix("No other session here is timed again; "))
    }

    // MARK: - Behind the circuit

    static func definition(
        _ line: LapLineSpec?, _ sectors: SectorSpec = SectorSpec(), configuration: String? = nil
    ) -> TrackDefinition {
        TrackDefinition(
            circuitID: "Q1", configuration: configuration, name: "Test", latitude: 50, longitude: 6, startFinish: line,
            sectors: sectors)
    }

    @Test func aSessionIsBehindByWhatItHasNoted() {
        let equal = SectorSpec()
        let moved = Self.entry(.circuit(Self.old, sectors: Self.gates))
        let current = Self.entry(.circuit(Self.new, sectors: Self.gates))
        let threeEqual = Self.entry(.file(sectors: equal))
        // A video's, or nobody knows: noted as such.
        let unsaid = Self.entry(.own(Self.old))
        // Every earlier build made three equal parts.
        let earlier = Self.entry(nil)
        let all = [moved, current, threeEqual, unsaid, earlier]
        var behind = TimingsBehind(in: all, definitions: [Self.definition(Self.new, Self.gates)])
        #expect(behind.line == [moved.id] && behind.sectors == [threeEqual.id, unsaid.id, earlier.id])
        // At a circuit split as they are, the ones that say so are not, nor those of an earlier build.
        behind = TimingsBehind(in: [threeEqual, unsaid, earlier], definitions: [Self.definition(nil)])
        #expect(behind.line.isEmpty && behind.sectors == [unsaid.id])
        // One split by the gates of its file is behind only once the circuit's sectors are chosen, three equal ones too.
        let gated = Self.entry(SessionTiming.file().split(byFileGates: Self.gates))
        var definition = Self.definition(nil)
        #expect(TimingsBehind(in: [gated], definitions: [definition]).isEmpty)
        definition.choose(equal)
        #expect(TimingsBehind(in: [gated], definitions: [definition]).sectors == [gated.id])
        // Nor is one at no circuit, nor one with no laps to split where there is no line to give it some.
        let none = [Self.entry(nil, laps: 0), Self.entry(nil, circuit: nil)]
        #expect(TimingsBehind(in: none, definitions: [Self.definition(nil, Self.gates)]).isEmpty)
    }

    /// Left without laps by **Stop**, or by a file that was not there, against one the line there is now gave none.
    @Test func oneWithNoLapsIsBehindUntilTheLineWasTriedOnIt() {
        let circuit = [Self.definition(Self.new, Self.gates)]
        var untimed = Self.entry(nil, laps: 0)
        let behind = TimingsBehind(in: [untimed], definitions: circuit)
        #expect(behind.untimed == [untimed.id] && behind.toTime == [untimed.id] && !behind.isEmpty)
        #expect(behind.line.isEmpty && behind.sectors.isEmpty)
        untimed.circuitLineTried = Self.new.leavingOut(2)
        #expect(TimingsBehind(in: [untimed], definitions: circuit).isEmpty, "the same line, whatever it leaves out")
        #expect(TimingsBehind(in: [untimed], definitions: [Self.definition(Self.clubs)]).untimed == [untimed.id])
        // The same of one that has laps, by the line before.
        var moved = Self.entry(.circuit(Self.old, sectors: Self.gates))
        moved.circuitLineTried = Self.new
        #expect(TimingsBehind(in: [moved], definitions: circuit).isEmpty)
        moved.circuitLineTried = Self.old
        #expect(TimingsBehind(in: [moved], definitions: circuit).line == [moved.id])
        // One measured in a straight line has none to have, and one in runs neither.
        var straight = Self.entry(nil, laps: 0)
        straight.measuresPerformance = true
        #expect(TimingsBehind(in: [straight], definitions: circuit).isEmpty)
        #expect(Self.retiming([straight]) == CircuitRetiming(), "nor is a line tried on it when one is placed")
        let elsewhere = Self.entry(nil, laps: 0, circuit: nil)
        #expect(TimingsBehind(in: [elsewhere], definitions: circuit).isEmpty)
    }

    @Test func whoseLineASessionGoesByIsItsConfigurationsFirst() {
        let short = Self.entry(nil, configuration: "Short")
        let key = CircuitKey.make("Q1", configuration: "Short")
        #expect(short.goesBy(lineUnder: "Q1") { _ in nil } && short.goesBy(lineUnder: key) { _ in nil })
        #expect(!short.goesBy(lineUnder: "Q1") { $0 == key ? Self.clubs : nil })
        #expect(short.goesBy(lineUnder: key) { _ in Self.clubs })
        #expect(!short.goesBy(lineUnder: "Q2") { _ in nil } && !Self.entry(nil).goesBy(lineUnder: key) { _ in nil })
    }

    // MARK: - The card

    /// The circuit's line is chosen for nobody but a session that nothing times: moved from one that has its file's
    /// laps, it would take those too.
    @Test func theCardOpensASessionTheLineTimesElseOneNothingTimes() {
        func opened(_ entries: [LogbookEntry]) -> CircuitTimingSession? { CircuitTimingSession(in: entries, at: "Q1") }
        func timed(_ timing: SessionTiming?, best: Double) -> LogbookEntry {
            var entry = Self.entry(timing)
            entry.bestLap = best
            return entry
        }
        let file = timed(.file(), best: 80)
        let (own, unknown) = (timed(.own(Self.old), best: 81), timed(nil, best: 82))
        let (slow, quick) = (timed(.circuit(Self.old), best: 92), timed(.circuit(Self.old), best: 90))
        let untimed = Self.entry(nil, laps: 0)
        var session = opened([file, own, slow, unknown, untimed, quick])
        #expect(session?.entry == quick && session?.choosing == nil)
        session = opened([file, own, unknown, untimed])
        #expect(session?.entry == untimed && session?.choosing == .circuit)
        for entry in [file, own, unknown] {
            session = opened([entry])
            #expect(session?.entry == entry && session?.choosing == nil)
        }
        session = opened([own, file])
        #expect(session?.entry == file)
        #expect(opened([Self.entry(nil, configuration: "Short"), Self.entry(nil, circuit: "Q2")]) == nil)
        // One measured in a straight line is not to be timed by the circuit's line.
        var straight = untimed
        straight.measuresPerformance = true
        #expect(opened([straight]) == nil && opened([straight, file])?.entry == file)
    }

    /// With nothing noted, the line an import tried is not offered: the usual layout's as it came with the app.
    @Test func theLineThatCameWithTheAppIsNotOfferedToOneWithNothingNoted() {
        func offered(_ entry: LogbookEntry, _ definitions: [TrackDefinition], shipped: LapLineSpec? = Self.new) -> Bool
        {
            TimingsBehind(in: [entry], definitions: definitions) { $0 == "Q1" ? shipped : nil }.untimed == [entry.id]
        }
        var untimed = Self.entry(nil, laps: 0)
        #expect(!offered(untimed, [Self.definition(Self.new)]))
        #expect(!offered(untimed, [Self.definition(Self.new.leavingOut(1))]))
        #expect(
            offered(untimed, [Self.definition(Self.clubs)])
                && offered(untimed, [Self.definition(Self.new)], shipped: nil))
        untimed.circuitLineTried = Self.clubs
        #expect(offered(untimed, [Self.definition(Self.new)]), "another was tried on it, and that is noted")
        // A configuration's own was not among those tried; the usual layout's was, for it too.
        let short = Self.entry(nil, laps: 0, configuration: "Short")
        var its = Self.definition(Self.new)
        #expect(!offered(short, [its]))
        its.configuration = "Short"
        #expect(offered(short, [its]))
        // One that is timed is behind whichever line moved.
        let moved = Self.entry(.circuit(Self.old))
        let behind = TimingsBehind(in: [moved], definitions: [Self.definition(Self.new)]) { _ in Self.new }
        #expect(behind.line == [moved.id])
    }

    /// A configuration without a line goes by the usual layout's, and never by its sectors.
    @Test func aConfigurationIsBehindTheLineItGoesBy() {
        let short = Self.entry(.circuit(Self.old, sectors: SectorSpec()), configuration: "Short")
        let usual = Self.definition(Self.new, Self.gates)
        #expect(TimingsBehind(in: [short], definitions: [usual]).line == [short.id])
        let current = Self.entry(.circuit(Self.new, sectors: SectorSpec()), configuration: "Short")
        #expect(TimingsBehind(in: [current], definitions: [usual]).isEmpty)
        let its = Self.definition(Self.old, configuration: "Short")
        #expect(TimingsBehind(in: [short], definitions: [usual, its]).isEmpty)
    }

    @Test func whatIsBehindAndWhatIsKeptIsSaid() {
        #expect(TimingsBehind.words(line: 1) == "1 session here is timed by the circuit's line as it was.")
        #expect(TimingsBehind.words(line: 3) == "3 sessions here are timed by the circuit's line as it was.")
        #expect(
            TimingsBehind.words(line: 0, untimed: 1)
                == "1 session here has no laps, and the circuit's line has not been tried on it.")
        #expect(
            TimingsBehind.words(line: 0, untimed: 2)
                == "2 sessions here have no laps, and the circuit's line has not been tried on them.")
        #expect(
            TimingsBehind.words(line: 1, untimed: 2)
                == "1 session here is timed by the circuit's line as it was; 2 have no laps, and its line has not been "
                + "tried on them.")
        #expect(
            TimingsBehind.words(sectors: 2)
                == "2 sessions here are split into other sectors than their circuit has now.")
        let short = CircuitKey.make("Q1", configuration: "Short")
        let usual = Self.definition(Self.new, Self.gates)
        #expect(
            CircuitTimingLine.make(key: "Q1", definitions: [usual]) == "Start/finish line kept; sectors: by a gate.")
        #expect(
            CircuitTimingLine.make(key: short, definitions: [usual])
                == "Start/finish line of the usual layout; sectors: 3, of equal length.")
        #expect(
            CircuitTimingLine.make(key: "Q1", definitions: [])
                == "No start/finish line yet; sectors: 3, of equal length.")
    }
}

// MARK: - Sectors

extension CircuitRetimingTests {
    /// Whatever times a session's laps, they are split as its own configuration is; one the line times again is with it.
    @Test func sectorsReachWhateverHasLapsOfThatConfiguration() {
        let quarters = SectorSpec(mode: .equalDistance, count: 4)
        let timed = Self.entry(.circuit(Self.old))
        let own = Self.entry(.own(Self.clubs, sectors: SectorSpec()))
        let file = Self.entry(.file(sectors: SectorSpec()))
        let there = Self.entry(.file(sectors: quarters))
        var (noted, short, untimed) = (file, file, file)
        (noted.id, noted.lapTiming) = (UUID(), nil)
        (short.id, short.configuration) = (UUID(), "Short")
        (untimed.id, untimed.lapTiming, untimed.laps) = (UUID(), nil, [])
        let all = [timed, own, file, there, noted, short, untimed]
        let sectors = CircuitRetiming(of: all, moving: "Q1", to: nil, sectors: quarters) { _ in Self.old }
        #expect(sectors.split == [timed, own, file, noted].map(\.id) && sectors.toTime.isEmpty)
        #expect(sectors.words() == "Also splits 4 other sessions here into these sectors.")
        #expect(
            sectors.words(missing: [own.id, UUID()])
                == "Also splits 3 other sessions here into these sectors; 1 keeps its sectors, as its file is "
                + "not there."
        )
        // Its laps are to be put right first, which it is asked about for.
        var wrong = file
        wrong.lapMeasurement = 0
        wrong.laps[0].isComplete = false
        #expect(
            wrong.needsLapReading
                && CircuitRetiming(of: [wrong], moving: "Q1", to: nil, sectors: quarters) { _ in nil }.due.isEmpty)
        let same = CircuitRetiming(of: all, moving: "Q1", to: nil, sectors: SectorSpec()) { _ in Self.old }
        #expect(!same.split.contains(noted.id) && same.split.contains(there.id))
        let both = CircuitRetiming(of: all, moving: "Q1", to: Self.new, sectors: quarters) { key in
            key == "Q1" ? Self.old : nil
        }
        #expect(both.again == [timed.id] && both.split == [own, file, noted].map(\.id))
        #expect(both.untimed == [untimed.id] && both.due == both.toTime + both.split)
        #expect(
            both.words(missing: [timed.id])
                .hasPrefix("Also times 1 other session here and splits 3 more into these sectors;"))
        #expect(
            CircuitRetiming(of: [there], moving: "Q1", to: Self.old, sectors: quarters) { _ in Self.old }.words()
                == "No other session here is timed or split again.")
        #expect(
            CircuitRetiming(of: [there], moving: "Q1", to: nil, sectors: quarters) { _ in Self.old }.words()
                == "No other session here is split again.")
    }

    // MARK: - The bar

    @Test func theBarSaysHowFarItIsAndWhatCameOfIt() {
        var activity = CircuitTimingActivity(.line, title: "Sonoma", total: 5, done: 2)
        #expect(activity.line == "Timing 3 of 5 sessions at Sonoma again…")
        activity.done = 5
        #expect(!activity.hasSummary && activity.line == "Timing 5 of 5 sessions at Sonoma again…")
        activity.bestsChanged = 2
        (activity.bestBefore, activity.bestNow) = (119, 118.4)
        #expect(
            activity.summary
                == "5 sessions timed again. The best lap changed in 2, and your personal best at Sonoma is now 1:58.40 "
                + "(was 1:59.00).")
        activity.bestNow = 119
        (activity.missing, activity.withoutLaps) = (1, 2)
        #expect(
            activity.summary
                == "2 sessions timed again. The best lap changed in 2. 1 session kept its laps: its file is not there. "
                + "2 sessions kept their laps: the line gives them none.")
        (activity.total, activity.done, activity.missing, activity.withoutLaps) = (1, 1, 0, 0)
        activity.bestsChanged = 1
        #expect(activity.summary == "1 session timed again. Its best lap changed.")
        // The first laps there are: no session's best is another than it was.
        activity = CircuitTimingActivity(.line, title: "Sonoma", total: 1, done: 1)
        activity.bestNow = 118.4
        #expect(activity.summary == "1 session timed again. Your personal best at Sonoma is now 1:58.40.")
        // The same to the hundredth is the same.
        activity.bestBefore = 118.4001
        #expect(!activity.hasSummary)
        activity = CircuitTimingActivity(.sectors, title: "", total: 1)
        #expect(activity.line == "Reading the sectors of 1 of 1 session again…")
        activity = CircuitTimingActivity(.both, title: "Sonoma", total: 4, done: 4)
        #expect(activity.line == "Reading 4 of 4 sessions at Sonoma again…" && !activity.hasSummary)
        (activity.missing, activity.withoutLaps) = (2, 1)
        #expect(
            activity.summary
                == "1 session timed or split again. 2 sessions kept what they had: their files are not there. 1 "
                + "session kept what it had: the line gives it none.")
    }
}
