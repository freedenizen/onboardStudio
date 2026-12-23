import CoreGraphics
import Foundation
import ProjectModel

/// Why no company had a satellite picture to measure a circuit's edges on (#942).
public struct NoMeasuringPicture: Error, Equatable {
    public enum Answer: Equatable, Sendable {
        case picture
        /// It has none of the place.
        case none
        case refused
        /// The driver's account has no requests left for now.
        case spent
        case unanswered
        /// The app stopped asking, at the most requests it makes for one picture.
        case tooMany
        /// The keychain did not give the key, so the company was not asked.
        case keyNotRead
    }

    /// What each source answered, in the order they were asked.
    public let answers: [(source: String, answer: Answer)]

    public static func == (one: Self, other: Self) -> Bool {
        one.answers.elementsEqual(other.answers) { $0 == $1 }
    }

    /// For whoever pressed the button: each company and what it said, and what can be done.
    public var words: String {
        answers.map { id, answer in
            let source = AerialPhotoSource.named(id)
            let company = source?.measuringOnly?.company ?? id
            return switch answer {
            case .picture: "\(company) has a picture."
            case .none: "\(company) has no picture of this circuit."
            case .refused: "\(company) refused your key. Check it in Settings."
            case .spent:
                "Your \(company) account has no requests left for now, so \(company) gave no picture. Your key is "
                    + "not at fault; your account says when there are more."
            case .unanswered: "\(company) did not answer. Check the connection and try again."
            case .tooMany:
                "\(company) had not given the whole picture after \(source?.measuringOnly?.mostRequests ?? 0) "
                    + "requests, so the app stopped asking."
            case .keyNotRead:
                "The keychain did not give your \(company) key, so \(company) was not asked. Unlock the keychain or "
                    + "let the app use the key, and try again."
            }
        }
        .joined(separator: " ")
    }
}

/// Asks the companies for a satellite picture to measure on. There is no folder here and nothing is written: the
/// picture is what is returned (#942).
enum MeasuringPicture {
    typealias Answers = [(source: String, answer: NoMeasuringPicture.Answer)]

    static func ask(
        _ sources: [AerialPhotoSource], for box: GeoBox, of circuit: String, with asker: AerialPhotoAsker, now: Date
    ) async throws -> (photo: AerialPhoto?, answers: Answers) {
        var answers: Answers = []
        // One at a time: what the first has is taken, and the next's account is left alone.
        for source in sources {
            let said = try await asker.ask([source], for: box, beating: 0)
            if let best = said.best {
                let record = AerialPhotoRecord(circuit: circuit, asked: box, source: source.id, fetched: now)
                if let photo = AerialPhoto(record: record, extent: best.extent, image: best.image) {
                    return (photo, answers + [(source.id, .picture)])
                }
            }
            answers.append((source.id, answer(of: said)))
        }
        return (nil, answers)
    }

    private static func answer(of said: AerialPhotoAsker.Said) -> NoMeasuringPicture.Answer {
        if !said.none.isEmpty { return .none }
        if !said.refused.isEmpty { return .refused }
        if !said.spent.isEmpty { return .spent }
        if !said.keyless.isEmpty { return .keyNotRead }
        return said.failure as? AerialPhotoFetcher.Failure == .tooMany ? .tooMany : .unanswered
    }
}
