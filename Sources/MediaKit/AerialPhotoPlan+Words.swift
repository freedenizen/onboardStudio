import Foundation
import ProjectModel
import TelemetryKit

// MARK: - What is said of a circuit's photo (#918, #942)

extension AerialPhotoPlan {
    /// What is the matter with a key: there is none, its publisher refused it, or the keychain did not give it.
    public enum KeyTrouble: Sendable { case missing, refused, notRead }

    /// The source whose key stands between the circuit and a photo, and why: what the button beside the words opens
    /// Settings at. `nil` with a photo, or where somebody else may still have one.
    public struct KeyWanted: Equatable, Sendable {
        public let source: AerialPhotoSource
        public let reason: KeyTrouble
    }

    public static func keyWanted(at circuit: Circuit, record: AerialPhotoRecord?, keys: Keys) -> KeyWanted? {
        guard record?.hasPhoto != true else { return nil }
        let covering = AerialPhotoSource.covering(circuit)
        if let refused = covering.first(where: { keys.isRefused(for: $0) && record?.hadNone($0) != true }) {
            return KeyWanted(source: refused, reason: .refused)
        }
        if let notRead = covering.first(where: { keys.isNotRead(for: $0) && record?.hadNone($0) != true }) {
            return KeyWanted(source: notRead, reason: .notRead)
        }
        // Those that want none are asked first, and may have it.
        guard let missing = covering.first(where: { keys.isMissing(for: $0) }),
            covering.allSatisfy({ keys.isMissing(for: $0) || record?.hadNone($0) == true })
        else { return nil }
        return KeyWanted(source: missing, reason: .missing)
    }

    /// What the circuit's card says of its photo: whose it is, that a key is wanted for it, was refused or could not be read, that
    /// there is none of the place, who did not answer, or that nobody has open ones there; `nil` while it has not
    /// been asked about.
    public static func line(for circuit: Circuit, record: AerialPhotoRecord?, keys: Keys = .none) -> String? {
        if let record, record.hasPhoto { return "Aerial photo: \(record.credit)" }
        if let absence = AerialPhotoSource.absence(at: circuit) { return absence }
        if let wanted = keyWanted(at: circuit, record: record, keys: keys) {
            return switch wanted.reason {
            case .missing: "Aerial photos of \(wanted.source.place) need a free key of your own"
            case .refused: "No aerial photo yet: the \(wanted.source.publisher) refused your key"
            case .notRead: "No aerial photo yet: the keychain did not give your key for \(wanted.source.place)"
            }
        }
        guard let record else { return nil }
        let silent = AerialPhotoSource.covering(circuit).filter(record.didNotAnswer)
        guard !silent.isEmpty else { return "No aerial photo for this area" }
        return "No aerial photo yet: \(AerialPhotoSource.asked(silent, joined: .and)) did not answer"
    }

    /// Why Track Edges… has no photo to show: who would be asked for one, the key one is wanted with, or who had none
    /// and who did not answer when they were.
    public static func whyNoPhoto(of circuit: Circuit, record: AerialPhotoRecord?, keys: Keys = .none) -> String {
        func sentence(_ sources: [AerialPhotoSource], _ rest: String) -> String {
            let who = AerialPhotoSource.asked(sources, joined: .and)
            return who.prefix(1).uppercased() + who.dropFirst() + rest
        }
        let edges = "A circuit's edges are measured on its aerial photo, and put right on it. "
        if let wanted = keyWanted(at: circuit, record: record, keys: keys) {
            switch wanted.reason {
            case .missing: break
            case .refused:
                return sentence([wanted.source], " refused your key, so there is no photo to measure the edges on. ")
                    + "Check the key in Settings. A new one can take some minutes to begin to work."
            case .notRead:
                return "The keychain did not give your key for \(wanted.source.place), so nobody was asked for a "
                    + "photo to measure the edges on. Unlock the keychain or let the app use the key, and try again."
            }
            return edges
                + "Photos of \(wanted.source.place) come from the \(wanted.source.publisher), which gives them "
                + "to anybody with a free key of their own. Enter yours in Settings."
        }
        let covering = AerialPhotoSource.covering(circuit).filter { !keys.isMissing(for: $0) }
        let none = covering.filter { record?.hadNone($0) == true }
        let silent = covering.filter { record?.didNotAnswer($0) == true }
        guard record?.hasPhoto == false, !(none + silent).isEmpty else {
            let from =
                covering.count == 1
                ? "The photo comes from \(AerialPhotoSource.asked(covering, joined: .and)), which is sent a box "
                    + "around the circuit and \(covering.first?.key == nil ? "nothing else" : "your key")."
                : "The app asks \(AerialPhotoSource.asked(covering, joined: .and)), one after another until one has "
                    + "it, and sends a box around the circuit and nothing else."
            return edges + from
        }
        let had = sentence(
            none, " had no photo of this circuit when \(none.count == 1 ? "it was" : "they were") last asked")
        guard !silent.isEmpty else { return had + ", so there is nothing to measure the edges on." }
        return (none.isEmpty ? "" : had + ". ") + sentence(silent, " did not answer, and may have one.")
    }
}
