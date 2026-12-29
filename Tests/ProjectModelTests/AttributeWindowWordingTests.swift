import Foundation
import ProjectModel
import Testing

/// What the Attributes window says in place of a view, and of the sessions being read again (#1041).
@Suite("Words of the Attributes window")
struct AttributeWindowWordingTests {
    private let losses: [AttributeWindowPlace.Loss] = [
        .carGone("Blue"), .sessionGone, .sessionMoved(from: "Blue", to: "Red"), .sessionMoved(from: "Blue", to: nil),
        .videoClosed, .fileGone, .followsLogbook, .unknown,
    ]

    @Test func theProcessingViewDoesNotSpeakOfMapping() {
        for loss in losses {
            let words = loss.title(onProcessing: true) + loss.explanation(onProcessing: true)
            #expect(!words.lowercased().contains("map"), "\(loss): \(words)")
            #expect(loss.explanation(onProcessing: false).contains("mapping"), "\(loss)")
        }
    }

    @Test func nothingChosenSaysWhereToGoOn() {
        let loss = AttributeWindowPlace.Loss.unknown
        #expect(loss.title(onProcessing: true) == "Nothing Chosen")
        #expect(loss.explanation(onProcessing: true).contains("choose the session in the Logbook"))
        #expect(
            loss.explanation(onProcessing: false)
                == "There is no car or session to map. Choose in the sidebar who the mapping is for.")
    }

    @Test func whatBecameOfTheSessionIsSaidOnBothViews() {
        let moved = AttributeWindowPlace.Loss.sessionMoved(from: "Blue", to: "Red")
        #expect(moved.explanation(onProcessing: false).hasPrefix("You were mapping Blue. The session is in Red now."))
        #expect(moved.explanation(onProcessing: true).hasPrefix("You had Blue here. The session is in Red now."))
    }

    @Test func oneSessionIsReadInTheSingular() {
        let ids = [UUID(), UUID()]
        var one = MappingReadingQueue()
        one.set(due: [(ids[0], "a")])
        #expect(one.line == "Reading 1 session again…")
        var two = MappingReadingQueue()
        two.set(due: ids.map { ($0, "a") })
        #expect(two.line == "Reading 1 of 2 sessions again…")
        _ = two.next()
        two.finish(.read)
        #expect(two.line == "Reading 2 of 2 sessions again…")
    }
}
