import Foundation

/// The corners a session's laps agree on (#585).
///
/// `CornerDetector` reads one lap at a time, and the laps of a session do not all find the same
/// corners: a slight kink after the line, or a lift near the end of the lap, is a corner on some
/// laps and not on others. Everything that numbers corners reads them off one reference lap — the
/// best, usually — so when that lap is one with the kink, the kink is a corner on the map, in the
/// coaching and in the naming sheet, and every count after it is one more than on the other laps.
///
/// So a corner of the reference lap is kept when most of the session's laps find a corner on the
/// same bend, and dropped when only a few do; and a corner most laps find that the reference lap
/// did not is added to it, placed where the reference lap drove that bend (#598,
/// `addingMissing(to:from:includesReference:along:)`).
public enum CornerAgreement {
    /// The fewest complete laps, the reference among them, for a vote to mean anything: with two,
    /// a kink on one is as much the circuit as its absence on the other.
    public static let minimumLaps = 3

    /// The share of the laps that must find a corner for it to be kept: more than this.
    public static let majority = 0.5

    /// `corners`, read off one lap, without those most of `others` — the corners each other lap
    /// found — do not find on the same bend.
    ///
    /// `includesReference` says whether `corners` came from one of the session's laps, which then
    /// votes for its own corners; a profile spliced from several laps or re-based from a rolling
    /// lap does not. Laps whose corners carry no position cannot be compared and do not vote, and
    /// with fewer than `minimumLaps` voting every corner is kept.
    public static func agreed(_ corners: [Corner], by others: [[Corner]], includesReference: Bool = true) -> [Corner] {
        let voters = others.filter { lap in lap.contains { $0.apexLatitude != nil } }
        let laps = voters.count + (includesReference ? 1 : 0)
        guard laps >= minimumLaps, corners.contains(where: { $0.apexLatitude != nil }) else { return corners }
        var found = [Int](repeating: includesReference ? 1 : 0, count: corners.count)
        for lap in voters {
            // One to one, closest pairs first, as names are pinned (#548): a kink a few metres
            // before a real turn must not be "found" on a lap that only has the turn, which it
            // would be if any corner within reach counted — the turn's bend is within reach.
            let pins = lap.compactMap { TurnName(label: "·", corner: $0) }
            for (index, match) in CornerNaming.match(corners, to: pins).enumerated() where match != nil {
                found[index] += 1
            }
        }
        return corners.enumerated().filter { index, corner in
            // A corner placed by distance alone cannot be found on another lap; it stays.
            corner.apexLatitude == nil || Double(found[index]) > Double(laps) * majority
        }.map(\.element)
    }

    /// The corners of every complete lap of `session` but `excluding`, each read on its own.
    static func cornersOfOtherLaps(
        in session: TelemetrySession, excluding number: Int?, options: CornerDetector.Options
    ) -> [[Corner]] {
        session.laps.filter { $0.isComplete && $0.end != nil && $0.number != number }.map {
            CornerDetector.corners(of: $0, in: session, options: options)
        }
    }
}

extension TelemetrySession {
    /// The corners of `reference`, one of this session's laps, that the session's laps agree on:
    /// its own that most laps find (#585), and those most laps find that it does not (#598).
    /// Every corner the lap finds in a project saved before #585 (`legacyCornersPerLap`), and none
    /// added in one saved before #598 (`legacyCornersOnlyDropped`). The turns set by hand, where
    /// the driver has set them (#794).
    public func agreedCorners(of reference: Lap, options: CornerDetector.Options = .init()) -> [Corner] {
        if let turns = handSetTurns(along: CornerDetector.Path(lap: reference, session: self, step: options.stepMeters))
        {
            return turns
        }
        let corners = CornerDetector.corners(of: reference, in: self, options: options)
        guard !legacyCornersPerLap else { return corners }
        let others = CornerAgreement.cornersOfOtherLaps(in: self, excluding: reference.number, options: options)
        let path = CornerDetector.Path(lap: reference, session: self, step: options.stepMeters)
        return agreeing(corners, with: others, includesReference: true, along: path)
    }

    /// The corners of `profile`, read from this session, that the session's laps agree on (#585,
    /// #598). A profile of one of the session's laps votes for its own corners; a spliced or
    /// re-based one is only voted on. The turns set by hand, where the driver has set them (#794),
    /// on a profile of any session at the circuit.
    public func agreedCorners(of profile: LapProfile, options: CornerDetector.Options = .init()) -> [Corner] {
        if let turns = handSetTurns(along: CornerDetector.Path(profile: profile, step: options.stepMeters)) {
            return turns
        }
        let corners = CornerDetector.corners(of: profile, options: options)
        guard !legacyCornersPerLap else { return corners }
        let lap = profile.isSpliced ? nil : profile.pieces.first.map(\.lapNumber).flatMap { $0 == 0 ? nil : $0 }
        let others = CornerAgreement.cornersOfOtherLaps(in: self, excluding: lap, options: options)
        let path = CornerDetector.Path(profile: profile, step: options.stepMeters)
        return agreeing(corners, with: others, includesReference: lap != nil, along: path)
    }

    /// The corners the laps find, as if no turn were set by hand: what Name Turns… shows beside
    /// the turns the driver set, and what tells a circuit's configurations apart (#549).
    public func detectedCorners(of profile: LapProfile, options: CornerDetector.Options = .init()) -> [Corner] {
        var detecting = self
        detecting.turnsSetByHand = false
        return detecting.agreedCorners(of: profile, options: options)
    }

    /// The turns set by hand on `path`; `nil` when none are set, and the corners are found.
    private func handSetTurns(along path: CornerDetector.Path?) -> [Corner]? {
        guard turnsSetByHand, !turnNames.isEmpty else { return nil }
        guard let path else { return [] }
        return HandSetTurns.corners(turnNames, along: path)
    }

    private func agreeing(
        _ corners: [Corner], with others: [[Corner]], includesReference: Bool, along path: CornerDetector.Path?
    ) -> [Corner] {
        let kept = CornerAgreement.agreed(corners, by: others, includesReference: includesReference)
        guard !legacyCornersOnlyDropped, let path else { return kept }
        return CornerAgreement.addingMissing(to: kept, from: others, includesReference: includesReference, along: path)
    }
}
