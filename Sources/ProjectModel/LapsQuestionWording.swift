import Foundation
import TelemetryKit

/// What the video says when it is to have its laps from the Logbook (#934). The question is an alert, which VoiceOver
/// reads as one: whole sentences, each on a line of its own.
extension LapsFollowingWording {
    /// Under **Use the Logbook's Laps and Sectors…**.
    public static let canFollow =
        "This file has a start/finish and sectors of its own. Its session in the Logbook has them too, and this video "
        + "can follow those."
    /// While the file is read, where that takes a moment.
    public static let readingBothWays = "Reading the laps both ways…"
    /// Asked for while the video is read again.
    public static let askedSoon =
        "The video is being read. Using the Logbook's laps is taken up as soon as that is done."
    /// An answer, or an offer taken up, that is not about the video and the Logbook as they are now.
    public static let askAgain =
        "The Logbook or this video has changed meanwhile, so nothing was done. Choose Use the Logbook's Laps and "
        + "Sectors… again if the file still offers it."

    public static func couldNotRead(_ file: String) -> String {
        "“\(file)” could not be read both ways, so nothing was done."
    }

    /// The video follows now, with what the question said.
    public static func taken(_ file: String) -> String { "“\(file)” has its laps from the Logbook now." }

    /// The same where there was nothing to ask about.
    public static func takenAlike(_ file: String) -> String {
        "“\(file)” is timed and divided the same in the Logbook. From now on it follows the Logbook when that changes. "
            + "Edit ▸ Undo takes that back."
    }

    /// The question's words.
    public static func words(_ question: LapsQuestion, file: String, session: String) -> String {
        let changes = [
            question.laps.map { laps($0, same: question.same, by: question.timing) },
            question.runLines.map(runLines),
            question.readsOn ? "What was recorded after the pause is read too." : nil,
            numbers(question), exported(question.exported, question.laps),
            question.sectors.map(sectors), question.circuit.map(circuit), question.turns.map(turns),
            question.edges.map(edges), question.reference.map { reference($0, of: question.referenceSession) },
            question.personalBest.map(personalBest),
        ].compactMap(\.self)
        return
            (["“\(file)” is the Logbook's session \(session). Following it changes this video:"] + changes + [
                "From then on the video follows the Logbook. Edit ▸ Undo gives back what it had."
            ]).joined(separator: "\n")
    }

    // MARK: - Its laps

    private static func time(_ seconds: Double?) -> String? { seconds.map { TimeParsing.lapTimeString($0) } }

    private static func count(_ laps: LapsQuestion.Laps) -> String {
        "\(laps.timed.count) \(laps.areRuns ? "run" : "lap")\(laps.timed.count == 1 ? "" : "s")"
    }

    private static func laps(
        _ change: LapsQuestion.Change<LapsQuestion.Laps>, same: LapsQuestion.Same?, by source: SessionTiming.Source?
    ) -> String {
        let (was, now) = (change.was, change.now)
        let how =
            switch source {
            case .file: "counted by the file"
            case .circuit: "timed by the circuit's line"
            case .own: "timed by the session's own line"
            case nil: "timed between the session's start and finish"
            }
        let noun = now.areRuns ? "runs" : "laps"
        guard !now.timed.isEmpty else {
            return was.timed.isEmpty
                ? "It still has no whole \(noun), \(how)."
                : "It has no whole \(noun) in place of \(count(was)), \(how)."
        }
        guard !was.timed.isEmpty else {
            return "It has \(count(now)), \(how)" + (time(now.timed.best).map { ", the best \($0)" } ?? "")
                + ". It had no whole ones."
        }
        let isAsMany = was.timed.count == now.timed.count && was.areRuns == now.areRuns
        let had = was.areRuns == now.areRuns ? "\(was.timed.count)" : count(was)
        let start = "It has \(count(now)) \(isAsMany ? "as before" : "in place of \(had)"), \(how)"
        if let old = time(was.timed.best), let new = time(now.timed.best), old != new {
            return start + ", and the best is \(new) in place of \(old)."
        }
        guard isAsMany, let same else { return start + "." }
        return switch same {
        case .renumbered: start + ", with other numbers."
        case .besidesWholeOnes: start + ". What is driven before, between or after them is counted otherwise."
        case .otherMoments: start + ", and they begin at other moments."
        }
    }

    private static func runLines(_ lines: LapsQuestion.RunLinesSetHere) -> String {
        switch lines {
        case .gone: "The start and finish set in this video go."
        case .replaced: "The session's start and finish take the place of those set in this video."
        }
    }

    /// The laps the video names, where their number is another or they are not there any more.
    private static func numbers(_ question: LapsQuestion) -> String? {
        let (was, now) = (question.laps?.was.areRuns == true, question.laps?.now.areRuns == true)
        let (old, new) = (was ? "run" : "lap", now ? "run" : "lap")
        var moved: [String] = []
        for lap in question.named.sorted(by: { $0.was < $1.was }) {
            guard let number = lap.now else { continue }
            let words = "\(old) \(lap.was) is \(new) \(number)"
            if !moved.contains(words) { moved.append(words) }
        }
        var sentences: [String] = []
        if moved.count > 2 {
            sentences.append("The \(old)s it names are the same ones under other numbers.")
        } else if !moved.isEmpty {
            sentences.append(moved.joined(separator: " and ").capitalizedFirst + ".")
        }
        // Once for those with the same end, as when both laps compared are gone.
        var gone: [(instead: String, laps: [Int])] = []
        for lap in question.named where lap.now == nil {
            let instead =
                switch lap.use {
                case .coached: "Coaching goes by the \(new) at the playhead"
                case .reference: "Coaching reads against the best \(new)"
                case .compared: lap.hasBest ? "Compare Laps takes the best \(new)" : "there is no Compare Laps any more"
                }
            if let index = gone.firstIndex(where: { $0.instead == instead }) {
                if !gone[index].laps.contains(lap.was) { gone[index].laps.append(lap.was) }
            } else {
                gone.append((instead, [lap.was]))
            }
        }
        for (instead, laps) in gone {
            let which = laps.sorted().map(String.init).joined(separator: " and ")
            let them = laps.count == 1 ? "\(old) \(which) is" : "\(old)s \(which) are"
            sentences.append("\(them.capitalizedFirst) not there any more, so \(instead).")
        }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    private static func exported(
        _ change: LapsQuestion.Change<ClosedRange<Int>?>?, _ laps: LapsQuestion.Change<LapsQuestion.Laps>?
    ) -> String? {
        guard let change, let was = change.was else { return nil }
        func words(_ range: ClosedRange<Int>, _ laps: LapsQuestion.Laps?) -> String {
            let noun = laps?.areRuns == true ? "run" : "lap"
            return range.count == 1
                ? "\(noun) \(range.lowerBound)" : "\(noun)s \(range.lowerBound) to \(range.upperBound)"
        }
        let old = words(was, laps?.was)
        guard let now = change.now else {
            return "The export was of \(old), not there any more, and is of the whole video."
        }
        return "The export is of \(words(now, laps?.now)) in place of \(old)."
    }

    // MARK: - Its sectors, circuit and turns

    private static func sectors(_ change: LapsQuestion.Change<SectorSpec>) -> String {
        func parts(_ spec: SectorSpec) -> (how: String, what: String) {
            switch spec.mode {
            case .equalDistance: return ("into", spec.count == 1 ? "1 part" : "\(spec.count) equal parts")
            case .cornerAware: return ("into", "\(spec.count) parts on the straights")
            case .manual:
                let gates = spec.lines.count
                return ("by", gates == 0 ? "no gate" : gates == 1 ? "1 gate" : "\(gates) gates")
            }
        }
        let (was, now) = (parts(change.was), parts(change.now))
        guard was != now else {
            return "Each lap is divided \(now.how) \(now.what) as before, at other places."
        }
        return "Each lap is divided \(now.how) \(now.what) in place of \(was.what)."
    }

    private static func circuit(_ change: LapsQuestion.Change<String?>) -> String {
        switch (change.was, change.now) {
        case (let was?, let now?): "Its circuit is \(now) in place of \(was)."
        case (nil, let now?): "Its circuit is \(now)."
        case (let was?, nil): "The Logbook has it at no circuit the app knows, in place of \(was)."
        case (nil, nil): "Its circuit is the Logbook's."
        }
    }

    private static func turns(_ turns: LapsQuestion.Turns) -> String {
        func names(_ count: Int) -> String { count == 1 ? "the name" : "the \(count) names" }
        let gone = turns.namesGone
        let naming: String? =
            switch (gone, turns.namesTaken) {
            case (0, 0): nil
            case (0, _): turns.count.now == 0 ? nil : "its turns have the circuit's names"
            case (_, 0): "\(names(gone)) this video has for its turns \(gone == 1 ? "goes" : "go")"
            default: "the circuit's names take the place of \(gone == 1 ? "one" : "\(gone)") this video has"
            }
        let (was, now) = (turns.count.was, turns.count.now)
        let corners =
            was != now
            ? "the map numbers \(now == 0 ? "no" : "\(now)") corner\(now == 1 ? "" : "s") in place of \(was)"
            : turns.elsewhere > 0
                ? "the map numbers \(turns.elsewhere == 1 ? "a corner" : "\(turns.elsewhere) corners") at another place"
                : naming == nil ? "the map gives its corners other numbers" : nil
        let sentence = [corners, naming].compactMap(\.self).joined(separator: ", and ").capitalizedFirst + "."
        guard gone > 0, turns.canBeSaved else { return sentence }
        return sentence
            + " To keep \(gone == 1 ? "it" : "them"), choose Save Start/Finish, Sectors and Corner Names for "
            + "This Track first."
    }

    private static func edges(_ edges: LapsQuestion.Edges) -> String {
        switch edges {
        case .taken: "The track's edges are the circuit's."
        case .replaced: "The circuit's track edges take the place of those this video has."
        case .gone: "The track edges this video has go, as the circuit has none."
        }
    }

    // MARK: - Laps of other sessions

    private static func words(_ lap: LapsQuestion.OtherLap) -> String {
        [lap.number.map { "lap \($0)" }, time(lap.seconds).map { "(\($0))" }].compactMap(\.self).joined(separator: " ")
    }

    private static func reference(_ change: LapsQuestion.Change<LapsQuestion.OtherLap?>, of session: String) -> String {
        guard let now = change.now else {
            return "Coaching reads it against its own best lap, as the Logbook gives none of \(session)."
        }
        guard let was = change.was else { return "Coaching reads it against \(words(now)) of \(session)." }
        guard words(was) != words(now) else {
            return "Coaching reads it against \(words(now)) of \(session) as the Logbook times that."
        }
        return "Coaching reads it against \(words(now)) of \(session) in place of \(words(was))."
    }

    private static func personalBest(_ change: LapsQuestion.Change<LapsQuestion.OtherLap?>) -> String {
        guard let now = time(change.now?.seconds) else { return "It has no personal best to draw any more." }
        guard let was = time(change.was?.seconds) else { return "The personal best it draws is \(now). It had none." }
        return was == now
            ? "The personal best it draws is the lap of \(now) as the Logbook times it."
            : "The personal best it draws is \(now) in place of \(was)."
    }
}

extension String {
    /// With a capital, and the rest as it is.
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
