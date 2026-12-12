import Foundation

/// Everything the coaching reading can be tuned by, with defaults that suit a club driver on a
/// GPS logger. None of it is tied to a logger or a circuit.
public struct CoachingOptions: Sendable, Hashable {
    public var corners = CornerDetector.Options()
    public var metrics = CornerMetrics.Options()
    /// The grip the corners are read against (#558): the car's in like conditions when the caller
    /// knows it, else the two laps' own.
    public var gripEnvelope: GripEnvelope?
    public var grip = GripUse.Options()
    /// How closely recorded G must follow the car's motion from the GPS to be read (#818); a lap
    /// whose G does not is read from the GPS, and the analysis warns.
    public var gChannels = GChannelCheck.Options()
    public var stepMeters = 2.0
    /// How the two laps are lined up; `nil` picks by distance within one session and by position
    /// across two.
    public var alignment: LapAlignment?
    /// How many opportunities make the headline.
    public var topCount = 3
    /// A corner losing less than this is not an opportunity.
    public var minimumLossSeconds = 0.03
    /// Brake points closer than this are "the same place".
    public var brakePointToleranceMeters = 5.0
    /// The step distances are said to (#555): 1 m on good GPS, coarser as the session's positions
    /// allow less. Set from the session by `analyse`; no difference finer than it is judged.
    public var distanceStepMeters = 1.0
    /// A minimum speed lower than the reference's by less than this fraction is "the same".
    public var minimumSpeedToleranceFraction = 0.02
    /// A minimum speed this far after the reference's is "late".
    public var minimumSpeedLateMeters = 10.0
    public var throttleToleranceMeters = 5.0
    public var coastingToleranceSeconds = 0.3
    /// Peak braking weaker than the reference's by this fraction is "softer".
    public var brakingEffortToleranceFraction = 0.15
    /// Consistency is judged on flying laps: complete laps no more than this fraction slower than
    /// the best. An out lap, an in lap or a lap behind traffic says nothing about repeatability.
    public var flyingLapTolerance = 0.10
    /// A corner whose brake points spread more than this across the session is inconsistent.
    public var consistentBrakeSpreadMeters = 10.0
    /// A corner whose minimum speeds spread more than this fraction of their mean is inconsistent.
    /// Five flying laps of the reference Sonoma session spread 3–10 % by corner; the corners a
    /// coach would call repeatable sit under 5 %.
    public var consistentSpeedSpreadFraction = 0.05
    /// Look for stretches the telemetry suggests were traffic (#572), for the Coaching window and
    /// `onboard coach` to offer. Off by default: a suggestion changes nothing until the driver
    /// marks the corner, so a render never needs them.
    public var suggestsTraffic = false
    public var trafficSuggestions = TrafficSuggestions.Options()

    public init() {}
}

/// What the notes are written in.
public struct CoachingUnits: Sendable, Hashable {
    public var speed: TelemetryUnit
    public var distance: TelemetryUnit

    public init(speed: TelemetryUnit = .kilometersPerHour, distance: TelemetryUnit = .meters) {
        self.speed = speed
        self.distance = distance
    }

    public static let metric = CoachingUnits()
    public static let imperial = CoachingUnits(speed: .milesPerHour, distance: .feet)
}

/// What kind of difference an opportunity is, which picks the suggestion.
public enum OpportunityKind: String, Sendable, Codable, CaseIterable {
    case brakedEarly
    case brakedLate
    case brakedSofter
    case overSlowed
    case minimumTooLate
    case throttleLate
    case coasting
    case slowExit
    case line
}

/// A corner's note: what happened, the evidence, and what to try.
public struct CoachingNote: Sendable, Equatable, Codable {
    /// "Turn 4: 0.31 s lost on entry"
    public let headline: String
    /// "Braked 18 m earlier than your best lap", "Minimum speed 4 km/h lower, 12 m after the apex"
    public let evidence: [String]
    /// What to try next time, phrased as an experiment.
    public let suggestion: String

    public init(headline: String, evidence: [String], suggestion: String) {
        self.headline = headline
        self.evidence = evidence
        self.suggestion = suggestion
    }
}

/// A corner where time went, ranked by how much.
public struct Opportunity: Sendable, Equatable, Codable, Identifiable {
    /// The corner's index, which is stable across references.
    public var id: Int { corner.index }
    /// 1 for the biggest loss.
    public let rank: Int
    public let corner: CornerComparison
    public let phase: CornerPhase
    public let kind: OpportunityKind
    public let timeLost: Double
    public let note: CoachingNote
}

/// Something the reading could not be sure of, for the window to say out loud.
public enum CoachingWarning: Sendable, Equatable, Codable {
    /// The two laps could not be lined up by place and were lined up by fraction of lap.
    case approximateAlignment
    /// Brake and throttle points came from the speed trace, not a pedal.
    case pedalsFromSpeedTrace
    /// A spliced reference changes lap inside these corners, so its speed can step there.
    case seamInCorner(labels: [String])
    /// Fewer than three complete laps: nothing to say about consistency.
    case tooFewLapsForConsistency
    /// These corners are marked as traffic or a flag on the lap or the reference (#571), and are
    /// not coached.
    case traffic(labels: [String])
    /// The recorded Lateral G and Longitudinal G did not follow the car's motion from the GPS on
    /// these laps, so grip and braking were read from the GPS instead (#818). Either a mapping
    /// names the wrong channels or the logger's own were off — calibrating, or moved in the car.
    /// `mappedByUser` when a mapping the user made names either of them
    /// (`TelemetrySession.mappedByUser`), which is when Map Attributes can help.
    case gChannelsDoNotFollowCar(mappedByUser: Bool)
}

/// One lap read against a reference: the delta, every corner, the opportunities in order, and
/// how consistent the driver was across the session.
public struct CoachingAnalysis: Sendable {
    public let lap: LapProfile
    public let reference: LapProfile
    /// How the notes name the reference: "your best lap", "lap 5", "Alex (Sunday)".
    public let referencePhrase: String
    public let delta: LapDeltaTrace
    public let corners: [CornerComparison]
    /// Every corner that lost time, biggest first, with its note; `top` is the headline.
    public let opportunities: [Opportunity]
    public let consistency: ConsistencyStats?
    public let warnings: [CoachingWarning]
    public let options: CoachingOptions
    /// Every stretch of the session the telemetry suggests may have been traffic (#572), when
    /// `options.suggestsTraffic` and the reference is a lap of the same session; the lap's own are
    /// also on its corners.
    public var suggestions: [TrafficSuggestion] = []

    /// The gap is the delta where the reference lap ends, as builds before #818 read it: set from a
    /// session whose project was saved by one of them (`TelemetrySession.legacyGapAtReferenceEnd`).
    public var gapAtReferenceEnd = false
    /// Whether the lap's or the reference's recorded G did not follow the car's motion from the
    /// GPS, so everything read from G was read from the GPS instead (#818).
    public var gFromGPS = false

    public var top: [Opportunity] { Array(opportunities.prefix(options.topCount)) }
    /// Seconds the lap finished behind (+) or ahead of (−) the reference: the difference of the
    /// two lap times as the headline prints them, each to hundredths, so "Lap 2 (1:56.90) against
    /// … (1:56.88): 0.02 s behind" always adds up, whatever the alignment (#818). The delta trace
    /// ends where the reference lap ends, which is short of the lap's own finish when the lap ran
    /// a few metres longer.
    public var totalLoss: Double {
        if gapAtReferenceEnd { return delta.total }
        return Self.lapTimeDifference(lap.duration, reference.duration)
    }

    /// `lap − reference` in seconds, each as `TimeParsing.lapTimeString(_:decimals: 2)` prints it.
    static func lapTimeDifference(_ lap: Double, _ reference: Double) -> Double {
        func printed(_ seconds: Double) -> Double {
            TimeParsing.seconds(from: TimeParsing.lapTimeString(seconds, decimals: 2)) ?? seconds
        }
        return ((printed(lap) - printed(reference)) * 100).rounded() / 100
    }
    /// Seconds the lap lost in the corners it was held up in (#571): part of `totalLoss`, and the
    /// part no note is about.
    public var trafficLoss: Double {
        corners.filter { $0.traffic?.onLap == true }.reduce(0) { $0 + max(0, $1.timeLost) }
    }

    /// `lap` of `session` against `reference` from the same session. `nil` when the lap or the
    /// reference cannot be profiled (no distance channel, an incomplete lap, no complete laps).
    public static func analyse(
        lap: Lap, reference: CoachingReference, in session: TelemetrySession, units: CoachingUnits = .metric,
        options: CoachingOptions = CoachingOptions()
    ) -> CoachingAnalysis? {
        guard let lapProfile = LapProfile(lap: lap, in: session, stepMeters: options.stepMeters),
            let referenceProfile = reference.resolve(in: session, stepMeters: options.stepMeters)
        else { return nil }
        return analyse(
            lap: lapProfile, in: session, reference: referenceProfile, referencePhrase: reference.phrase,
            sameSession: true, units: units, options: options)
    }

    /// A reference read once and shared by every lap measured against it: its corners and how it
    /// took them, how the notes name it, and the session's consistency when it is the same session
    /// (`CoachingTrack` reads a whole session this way).
    public struct ReferenceReading: Sendable {
        public let profile: LapProfile
        public let corners: [Corner]
        public let metrics: [CornerMetrics]
        public let phrase: String
        public let sameSession: Bool
        public let consistency: ConsistencyStats?
        /// The session's traffic suggestions (#572), read once for every lap measured against it.
        public let suggestions: [TrafficSuggestion]
        /// Whether `profile` reads its G from the GPS because its recorded G did not follow the car
        /// (#818), or because the lap measured against it did not.
        public let gFromGPS: Bool
        /// Which way `profile`'s lateral G counts a turn, so its grip is read right positive
        /// (#830); `nil` when neither it nor, from its own session, the session's laps can say.
        let lateralG: LateralGConvention?

        /// `consistency` is read from `session` when `sameSession`, over the reference's corners,
        /// and so are the traffic suggestions when the options ask for them.
        public init(
            profile: LapProfile, phrase: String, sameSession: Bool, session: TelemetrySession,
            options: CoachingOptions = CoachingOptions()
        ) {
            let checked = profile.checkingG(in: session, options: options.gChannels)
            self.profile = checked.profile
            gFromGPS = checked.fromGPS
            lateralG = checked.profile.lateralGConvention(in: sameSession ? session : nil, options: options.gChannels)
            self.phrase = phrase
            self.sameSession = sameSession
            // The session's laps vote on a reference of its own; a reference from another session
            // is read as it is, its own laps not being here (#585).
            // The turns set by hand are the circuit's, so they are a reference's from any session
            // there (#794).
            corners =
                sameSession || session.turnsSetByHand
                ? session.agreedCorners(of: profile, options: options.corners)
                : CornerDetector.corners(of: profile, options: options.corners)
            metrics = CornerMetrics.measure(corners: corners, of: checked.profile, options: options.metrics)
            consistency = sameSession ? ConsistencyStats.measure(in: session, corners: corners, options: options) : nil
            suggestions =
                sameSession && options.suggestsTraffic
                ? TrafficSuggestions.find(in: session, corners: corners, options: options) : []
        }

        /// The same reading with the reference's G read from the GPS, for a lap whose own recorded G
        /// does not follow the car: both sides of a comparison read G the same way (#818).
        func readingGFromGPS(options: CoachingOptions) -> ReferenceReading {
            guard !gFromGPS else { return self }
            let gps = profile.readingGFromGPS()
            return ReferenceReading(
                profile: gps, corners: corners,
                metrics: CornerMetrics.measure(corners: corners, of: gps, options: options.metrics), phrase: phrase,
                sameSession: sameSession, consistency: consistency, suggestions: suggestions, gFromGPS: true,
                lateralG: .rightPositive)
        }

        private init(
            profile: LapProfile, corners: [Corner], metrics: [CornerMetrics], phrase: String, sameSession: Bool,
            consistency: ConsistencyStats?, suggestions: [TrafficSuggestion], gFromGPS: Bool,
            lateralG: LateralGConvention?
        ) {
            self.profile = profile
            self.corners = corners
            self.metrics = metrics
            self.phrase = phrase
            self.sameSession = sameSession
            self.consistency = consistency
            self.suggestions = suggestions
            self.gFromGPS = gFromGPS
            self.lateralG = lateralG
        }
    }

    /// A lap profile against a reference profile, from the same session or another: `sameSession`
    /// picks distance alignment when the options leave it open, and lets consistency be read
    /// from `session`'s other laps.
    public static func analyse(
        lap: LapProfile, in session: TelemetrySession, reference: LapProfile, referencePhrase: String,
        sameSession: Bool, units: CoachingUnits = .metric, options: CoachingOptions = CoachingOptions()
    ) -> CoachingAnalysis? {
        let reading = ReferenceReading(
            profile: reference, phrase: referencePhrase, sameSession: sameSession, session: session, options: options)
        return analyse(lap: lap, in: session, against: reading, units: units, options: options)
    }

    /// The reading with the reference already read.
    public static func analyse(
        lap: LapProfile, in session: TelemetrySession, against reading: ReferenceReading, units: CoachingUnits,
        options: CoachingOptions
    ) -> CoachingAnalysis? {
        let options = options.withGPSPrecision(of: session)
        // G that does not follow the car is read from the GPS, on both laps when on either, so a
        // card never sets a wrong channel against a right one (#818).
        let checked = lap.checkingG(in: session, options: options.gChannels)
        let gFromGPS = checked.fromGPS || reading.gFromGPS
        let lap = gFromGPS ? checked.profile.readingGFromGPS() : lap
        let reading = gFromGPS ? reading.readingGFromGPS(options: options) : reading
        let reference = reading.profile
        let referencePhrase = reading.phrase
        let sameSession = reading.sameSession
        let consistency = reading.consistency
        let alignment = options.alignment ?? (sameSession ? .distance : .byPosition)
        guard let delta = LapDeltaTrace(lap: lap, reference: reference, alignment: alignment) else { return nil }
        let referenceCorners = reading.corners
        let referenceMetrics = reading.metrics
        // The same corners on the lap, wherever the alignment says they are.
        let lapCorners = referenceCorners.map { corner in
            Corner(
                startDistance: delta.lapDistance(atReferenceDistance: corner.startDistance),
                endDistance: delta.lapDistance(atReferenceDistance: corner.endDistance),
                apexDistance: delta.lapDistance(atReferenceDistance: corner.apexDistance),
                headingChangeDegrees: corner.headingChangeDegrees, lapLengthMeters: lap.lengthMeters)
        }
        let lapMetrics = CornerMetrics.measure(corners: lapCorners, of: lap, options: options.metrics)
        var comparisons = CornerComparison.compare(
            lap: lapMetrics, reference: referenceMetrics, delta: delta,
            labels: session.cornerNames(for: referenceCorners).map(\.label))
        // The marks are the session's: the reference is read against them only when it is a lap
        // of the same session.
        markTraffic(&comparisons, lap: lap, reference: sameSession ? reference : nil, delta: delta, in: session)
        attach(reading.suggestions, to: &comparisons, lap: lap)
        markGPSGaps(&comparisons, lap: lap, reference: sameSession ? reference : nil, delta: delta, in: session)
        if !session.legacyNoGripNotes {
            readGrip(
                &comparisons, lap: lap, corners: lapCorners, in: session, reading: reading,
                referenceCorners: referenceCorners, options: options)
        }
        var warnings: [CoachingWarning] = []
        if delta.confidence == 0 && alignment != delta.alignment { warnings.append(.approximateAlignment) }
        if lapMetrics.contains(where: { $0.brakeSource == .speedTrace }) { warnings.append(.pedalsFromSpeedTrace) }
        let seamed = comparisons.filter { comparison in
            reference.seams.contains { seam in
                seam > comparison.reference.corner.startDistance && seam < comparison.reference.corner.endDistance
            }
        }
        if !seamed.isEmpty { warnings.append(.seamInCorner(labels: seamed.map(\.label))) }
        if sameSession, consistency == nil { warnings.append(.tooFewLapsForConsistency) }
        let held = comparisons.filter { $0.traffic != nil }
        if !held.isEmpty { warnings.append(.traffic(labels: held.map(\.label))) }
        if gFromGPS {
            let mapped = !session.mappedByUser.isDisjoint(with: [.lateralG, .longitudinalG])
            warnings.append(.gChannelsDoNotFollowCar(mappedByUser: mapped))
        }
        let opportunities = Coaching.rank(
            comparisons, consistency: consistency, referencePhrase: referencePhrase, units: units, options: options)
        return CoachingAnalysis(
            lap: lap, reference: reference, referencePhrase: referencePhrase, delta: delta, corners: comparisons,
            opportunities: opportunities, consistency: consistency, warnings: warnings, options: options,
            suggestions: reading.suggestions, gapAtReferenceEnd: session.legacyGapAtReferenceEnd, gFromGPS: gFromGPS)
    }
}

extension CoachingAnalysis {
    /// Marks each corner a traffic mark covers, on the lap at the aligned place and on the
    /// reference where it is given.
    static func markTraffic(
        _ comparisons: inout [CornerComparison], lap: LapProfile, reference: LapProfile?, delta: LapDeltaTrace,
        in session: TelemetrySession
    ) {
        guard !session.traffic.isEmpty else { return }
        for index in comparisons.indices {
            let comparison = comparisons[index]
            let range =
                comparison.range ?? comparison.reference
                .phaseStart...max(
                    comparison.reference.phaseStart, comparison.reference.phaseEnd)
            let onLap = lap.traffic(
                from: delta.lapDistance(atReferenceDistance: range.lowerBound),
                to: delta.lapDistance(atReferenceDistance: range.upperBound), in: session.traffic)
            let onReference = reference?.traffic(from: range.lowerBound, to: range.upperBound, in: session.traffic)
            guard let span = onLap ?? onReference else { continue }
            comparisons[index].traffic = CornerTraffic(
                kind: span.kind, onLap: onLap != nil, onReference: onReference != nil)
        }
    }

    /// The stretch of session time a corner was read over on the lap: what marking the corner
    /// as traffic marks.
    public func sessionTimes(of comparison: CornerComparison) -> ClosedRange<Double> {
        let range =
            comparison.range ?? comparison.reference
            .phaseStart...max(
                comparison.reference.phaseStart, comparison.reference.phaseEnd)
        let start = lap.sessionTime(atDistance: delta.lapDistance(atReferenceDistance: range.lowerBound))
        let end = lap.sessionTime(atDistance: delta.lapDistance(atReferenceDistance: range.upperBound))
        return min(start, end)...max(start, end)
    }
}

/// The rules that turn corner comparisons into ranked opportunities with notes.
public enum Coaching {
    struct Candidate {
        var comparison: CornerComparison
        var phase: CornerPhase
        var kind: OpportunityKind
    }

    /// Corners that lost time, biggest loss first, each with the phase, the kind of difference
    /// and a note. A corner whose loss the next corner wins back is a compromise that paid, not
    /// an opportunity, and is left out; so is a corner marked as traffic on either lap (#571).
    public static func rank(
        _ comparisons: [CornerComparison], consistency: ConsistencyStats?, referencePhrase: String,
        units: CoachingUnits, options: CoachingOptions
    ) -> [Opportunity] {
        var candidates: [Candidate] = []
        for (position, comparison) in comparisons.enumerated() {
            guard comparison.traffic == nil, comparison.timeLost >= options.minimumLossSeconds,
                let phase = comparison.worstPhase
            else { continue }
            if position + 1 < comparisons.count {
                let next = comparisons[position + 1]
                if next.traffic == nil, next.timeLost < 0, -next.timeLost >= comparison.timeLost { continue }
            }
            let kind = kind(of: comparison, phase: phase, options: options)
            candidates.append(Candidate(comparison: comparison, phase: phase, kind: kind))
        }
        candidates.sort { $0.comparison.timeLost > $1.comparison.timeLost }
        return candidates.enumerated().map { offset, candidate in
            let note = CoachingNotes.note(
                CoachingNotes.Context(
                    comparison: candidate.comparison, phase: candidate.phase, kind: candidate.kind,
                    spread: consistency?.spread(ofCorner: candidate.comparison.index), referencePhrase: referencePhrase,
                    units: units, options: options))
            return Opportunity(
                rank: offset + 1, corner: candidate.comparison, phase: candidate.phase, kind: candidate.kind,
                timeLost: candidate.comparison.timeLost, note: note)
        }
    }

    /// The differences between the two readings of a corner that the rules look at.
    struct Differences {
        /// Metres the lap braked before the reference did; nil when either did not brake.
        let brake: Double?
        let softer: Bool
        /// Fraction by which the minimum speed fell short.
        let speedShortfall: Double
        /// Metres the slowest point came after the reference's.
        let minimumLate: Double
        let throttleLate: Double
        let coasting: Double
        let slowerExit: Bool

        init(_ comparison: CornerComparison, options: CoachingOptions) {
            let lap = comparison.lap
            let reference = comparison.reference
            // A brake point read across a dropout is a guess (#555).
            if !comparison.gpsGap, let own = lap.brakePointMeters, let theirs = reference.brakePointMeters {
                brake = own - theirs
            } else {
                brake = nil
            }
            if let own = lap.peakBrakingG, let theirs = reference.peakBrakingG, theirs > 0 {
                softer = own < theirs * (1 - options.brakingEffortToleranceFraction)
            } else {
                softer = false
            }
            speedShortfall = reference.minimumSpeed > 0 ? 1 - lap.minimumSpeed / reference.minimumSpeed : 0
            minimumLate = lap.minimumSpeedMeters - reference.minimumSpeedMeters
            throttleLate = (lap.throttlePickupMeters ?? 0) - (reference.throttlePickupMeters ?? 0)
            coasting = (lap.coastingSeconds ?? 0) - (reference.coastingSeconds ?? 0)
            slowerExit = lap.exitSpeed < reference.exitSpeed * (1 - options.minimumSpeedToleranceFraction)
        }
    }

    /// What kind of difference the worst phase shows, by the first rule that fits.
    public static func kind(
        of comparison: CornerComparison, phase: CornerPhase, options: CoachingOptions
    ) -> OpportunityKind {
        let differences = Differences(comparison, options: options)
        switch phase {
        case .braking: return brakingKind(differences, options: options)
        case .entry: return entryKind(differences, options: options)
        case .apex: return apexKind(differences, options: options)
        case .exit: return exitKind(differences, options: options)
        }
    }

    static func brakingKind(_ d: Differences, options: CoachingOptions) -> OpportunityKind {
        if let brake = d.brake, brake > options.brakeTolerance { return .brakedEarly }
        if let brake = d.brake, brake < -options.brakeTolerance { return .brakedLate }
        if d.softer { return .brakedSofter }
        return d.speedShortfall > options.minimumSpeedToleranceFraction ? .overSlowed : .line
    }

    static func entryKind(_ d: Differences, options: CoachingOptions) -> OpportunityKind {
        if d.speedShortfall > options.minimumSpeedToleranceFraction { return .overSlowed }
        if d.minimumLate > options.lateTolerance { return .minimumTooLate }
        if let brake = d.brake, brake > options.brakeTolerance { return .brakedEarly }
        return .line
    }

    static func apexKind(_ d: Differences, options: CoachingOptions) -> OpportunityKind {
        if d.minimumLate > options.lateTolerance { return .minimumTooLate }
        if d.coasting > options.coastingToleranceSeconds { return .coasting }
        if d.throttleLate > options.throttleTolerance { return .throttleLate }
        return d.speedShortfall > options.minimumSpeedToleranceFraction ? .overSlowed : .line
    }

    static func exitKind(_ d: Differences, options: CoachingOptions) -> OpportunityKind {
        if d.throttleLate > options.throttleTolerance { return .throttleLate }
        if d.coasting > options.coastingToleranceSeconds { return .coasting }
        return d.slowerExit ? .slowExit : .line
    }
}
