import Foundation
import TelemetryKit

/// The turns of a circuit whose start/finish line is moved, kept on their bends (#934).
///
/// A turn nobody has named is called by its place in the lap, counted from the line, and a goal and a plan keep a
/// turn by what it is called. Move the line past turn 1 and what was turn 5 is turn 4: the goal then measures
/// another bend, and says nothing of it. So what the turns are called is pinned to them first, as naming one of
/// them in Name Turns… pins the rest.
public struct TurnPins: Sendable, Equatable {
    /// The turns with what they are called now.
    public var names: [TurnName]
    /// The turns a goal or the plan is on, in the order of the lap.
    public var goalLabels: [String]
    public var planLabels: [String]

    /// The turns goals and the plan at a circuit are on; `nil` when its turns are named, which a moved line
    /// leaves alone, or when there are none.
    public struct Kept: Sendable, Equatable {
        var goals: Set<String>
        var plan: Set<String>
        var legacy: [String]

        public init?(definition: TrackDefinition?, key: String, goals: [Goal], plan: NextSessionPlan?) {
            guard definition?.turnNames.isEmpty ?? true else { return nil }
            self.goals = Set(goals.filter { $0.circuitKey == key }.compactMap(\.target.cornerLabel))
            self.plan = Set((plan?.experiments ?? []).map(\.cornerLabel).filter { !$0.isEmpty })
            legacy = definition?.cornerLabels ?? []
            if self.goals.isEmpty, self.plan.isEmpty { return nil }
        }
    }

    /// `nil` when the move leaves every bend what it is called, or no goal or plan is on one of them. `before` is a
    /// session with the laps it has, and `after` the same with those of the line where it is to be.
    public init?(_ kept: Kept, before: TelemetrySession, after: TelemetrySession) {
        self.init(kept, before: Self.corners(of: before), after: Self.corners(of: after))
    }

    init?(_ kept: Kept, before: [Corner], after: [Corner]) {
        let labels = CornerNaming.names(for: before, pinned: [], legacy: kept.legacy).map(\.label)
        goalLabels = labels.filter(kept.goals.contains)
        planLabels = labels.filter(kept.plan.contains)
        names = CornerNaming.naming(before, as: labels, pinned: [])
        guard !goalLabels.isEmpty || !planLabels.isEmpty else { return nil }
        let counted = CornerNaming.names(for: after, pinned: [], legacy: kept.legacy).map(\.label)
        let bends = CornerNaming.match(after, to: names)
        guard zip(bends, counted).contains(where: { bend, label in bend.map { names[$0].label != label } ?? false })
        else { return nil }
    }

    /// The corners of the best lap, found as if nothing were named.
    private static func corners(of session: TelemetrySession) -> [Corner] {
        guard let best = LapDeltas.sessionBest(in: session), let profile = LapProfile(lap: best, in: session)
        else { return [] }
        return session.detectedCorners(of: profile)
    }

    /// Said before Done: "You have goals on turns 3 and 5 here. The turns keep their numbers."
    public var words: String { words(of: nil) }

    /// Of a configuration that goes by the usual layout's line: "You have goals on turns 3 and 5 of Club Course. …"
    public func words(of configuration: String?) -> String {
        let place = configuration.map { "of \($0)" } ?? "here"
        func turns(_ labels: [String]) -> String {
            labels.count == 1
                ? "turn \(labels[0])"
                : "turns \(labels.dropLast().joined(separator: ", ")) and \(labels[labels.count - 1])"
        }
        let both = goalLabels + planLabels.filter { !goalLabels.contains($0) }
        let what =
            switch (goalLabels.count, planLabels.count) {
            case (0, _):
                "Your plan \(configuration == nil ? "here" : "for \(configuration ?? "")") is for \(turns(both))"
            case (1, 0): "You have a goal on \(turns(both)) \(place)"
            case (_, 0): "You have goals on \(turns(both)) \(place)"
            default: "You have goals and a plan for \(turns(both)) \(place)"
            }
        return "\(what). The turns keep their numbers."
    }
}
