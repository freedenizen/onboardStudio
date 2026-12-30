import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// Edit ▸ Undo with the keyboard in the conditions of a session or a day, or in the day's Car or Driver. They kept the
/// words typed through an Undo, and wrote them again when they were left (#1055).
@MainActor
@Suite("Undo in the Logbook's conditions, and a day's car and driver (#1055)", .serialized)
struct ConditionsFieldUndoTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    /// What the fields write, of a session and of a day alike.
    struct Words: Equatable, Sendable {
        var car = "Old"
        var driver = "Old"
        var notes = "Old"
        var conditions: SessionConditions = {
            var conditions = SessionConditions()
            conditions.ambientCelsius = 20
            conditions.tyres = "Old"
            conditions.setup = "Old"
            return conditions
        }()
    }
    typealias Document = Stepped<Words>

    enum Kind: String, CaseIterable, CustomTestStringConvertible {
        case air, tyres, changes, notes
        /// The same view as a session's, over a day.
        case dayNotes
        case car, driver
        var testDescription: String { rawValue }

        /// Which of its view's fields it is, from the top.
        var index: Int {
            switch self {
            case .air, .car: 0
            case .tyres, .driver: 1
            case .changes: 2
            case .notes, .dayNotes: 3
            }
        }

        private static let unit = TemperatureDisplayUnit.chosen(
            UserDefaults.standard.value(for: Preferences.temperatureUnit))
        /// What the field shows to begin with, once typed in, and once changed from elsewhere.
        var old: String { self == .air ? shown(20) : "Old" }
        var typed: String { self == .air ? "77" : "New" }
        var other: String { self == .air ? shown(30) : "Other" }

        private func shown(_ celsius: Double) -> String { Self.unit.fieldText(celsius: celsius) }

        func set(_ new: String, in words: inout Words) {
            switch self {
            case .air:
                words.conditions.ambientCelsius = Self.unit.celsius(fromField: new)
            case .tyres: words.conditions.tyres = new
            case .changes: words.conditions.setup = new
            case .notes, .dayNotes: words.notes = new
            case .car: words.car = new
            case .driver: words.driver = new
            }
        }

        func value(in words: Words) -> String {
            switch self {
            case .air: words.conditions.ambientCelsius.map(shown) ?? ""
            case .tyres: words.conditions.tyres
            case .changes: words.conditions.setup
            case .notes, .dayNotes: words.notes
            case .car: words.car
            case .driver: words.driver
            }
        }
    }

    private struct Fields: View {
        let kind: Kind
        let document: Document
        private static let session = LogbookEntry(
            file: .init(path: "/nowhere/gps.csv", contentHash: "a", byteCount: 1, importerID: "x"), date: nil)
        private static let day = TrackDay(date: Date(timeIntervalSince1970: 0), circuitID: nil, trackName: "Somewhere")

        var body: some View {
            switch kind {
            case .air, .tyres, .changes, .notes:
                ConditionsEditor(entry: entry) { new in
                    write {
                        $0.conditions = new.conditions
                        $0.notes = new.notes
                    }
                }
            case .dayNotes:
                ConditionsEditor(day: day, save: save)
            case .car, .driver:
                TrackDayHeader(day: day, sessions: [], save: save, addSessions: {}, remove: {})
            }
        }

        private var entry: LogbookEntry {
            var entry = Self.session
            entry.conditions = document.value.conditions
            entry.notes = document.value.notes
            return entry
        }

        private var day: TrackDay {
            var day = Self.day
            (day.car, day.driver, day.notes) = (document.value.car, document.value.driver, document.value.notes)
            day.conditions = document.value.conditions
            return day
        }

        private func save(_ new: TrackDay) {
            write {
                ($0.car, $0.driver, $0.notes) = (new.car, new.driver, new.notes)
                $0.conditions = new.conditions
            }
        }

        private func write(_ change: (inout Words) -> Void) { document.edit("Type", change) }
    }

    private func stage(_ kind: Kind) async throws -> (Document, FieldStage) {
        let document = Document(Words())
        let view = Fields(kind: kind, document: document)
        return (document, try await FieldStage(view, undo: document.undo, field: kind.index))
    }

    @Test(arguments: Kind.allCases) func undoTakesBackWhatWasTyped(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        func expect(_ words: String, undo: String, redo: String, at location: SourceLocation = #_sourceLocation) {
            #expect(kind.value(in: document.value) == words, sourceLocation: location)
            #expect(stage.shows == words, sourceLocation: location)
            #expect(stage.undoTitle == undo, sourceLocation: location)
            #expect(stage.redoTitle == redo, sourceLocation: location)
        }
        #expect(stage.shows == kind.old)
        try await stage.type(kind.typed)
        #expect(document.edits.isEmpty)
        try await stage.pressReturn()
        #expect(stage.isEditing)
        expect(kind.typed, undo: "Undo Type", redo: "–")
        try await stage.undo()
        expect(kind.old, undo: "–", redo: "Redo Type")
        try await stage.redo()
        expect(kind.typed, undo: "Undo Type", redo: "–")
        try await stage.undo()
        try await stage.leave()
        expect(kind.old, undo: "–", redo: "Redo Type")
        #expect(document.edits == ["Type"])
    }

    @Test(arguments: Kind.allCases) func anEditMadeElsewhereShowsAndIsWhatUndoNames(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        document.edit("Change") { kind.set(kind.other, in: &$0) }
        try await stage.settle()
        #expect(stage.shows == kind.other && stage.undoTitle == "Undo Change")
        try await stage.undo()
        #expect(stage.shows == kind.old && stage.undoTitle == "–" && stage.redoTitle == "Redo Change")
        try await stage.redo()
        try await stage.leave()
        #expect(stage.shows == kind.other && kind.value(in: document.value) == kind.other)
        #expect(document.edits == ["Change"] && stage.undoTitle == "Undo Change")
    }

    /// Changed while the keyboard is in another field, or in none: that field's leaving wrote back what it had been.
    @Test(arguments: Kind.allCases) func leavingAnotherFieldKeepsAnEditMadeElsewhere(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        document.edit("Change") { words in
            for other in Kind.allCases { other.set(other.other, in: &words) }
        }
        try await stage.settle()
        let changed = document.value
        try await stage.leave()
        #expect(document.value == changed && document.edits == ["Change"] && stage.undoTitle == "Undo Change")
    }

    @Test(arguments: Kind.allCases, [true, false])
    func whatIsTypedIsOneStep(_ kind: Kind, withReturn: Bool) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type(kind.typed)
        #expect(document.edits.isEmpty)
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect(kind.value(in: document.value) == kind.typed && document.edits == ["Type"])
        #expect(stage.undoTitle == "Undo Type")
        try await stage.undo()
        #expect(document.value == Words() && stage.shows == kind.old && stage.undoTitle == "–")
    }

    /// Before Return ⌘Z is the field's; and typing taken back is not written.
    @Test(arguments: Kind.allCases, [true, false])
    func typingTakenBackIsNotWritten(_ kind: Kind, withReturn: Bool) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type(kind.typed)
        #expect(stage.undoTitle == "Undo Typing")
        try await stage.undo()
        #expect(stage.shows == kind.old && stage.isEditing)
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        #expect(document.value == Words() && stage.shows == kind.old && document.edits.isEmpty)
        #expect(stage.undoTitle == "–")
    }

    /// Weather chosen, or anything else of the same editor changed, while words are being typed.
    @Test(arguments: Kind.allCases, [true, false])
    func whatIsBeingTypedStaysWhenTheRestChanges(_ kind: Kind, withReturn: Bool) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type(kind.typed)
        document.edit("Change") { words in
            for other in Kind.allCases { other.set(other.other, in: &words) }
            words.conditions.weather = .sunny
        }
        try await stage.settle()
        #expect(stage.shows == kind.typed && stage.undoTitle == "Undo Typing")
        var expected = document.value
        if withReturn { try await stage.pressReturn() } else { try await stage.leave() }
        kind.set(kind.typed, in: &expected)
        #expect(document.value == expected && document.edits == ["Change", "Type"])
        try await stage.undo()
        #expect(stage.shows == kind.other && stage.undoTitle == "Undo Change")
    }

    @Test(arguments: Kind.allCases) func escapePutsTheValueBack(_ kind: Kind) async throws {
        let (document, stage) = try await stage(kind)
        defer { stage.close() }
        try await stage.type(kind.typed)
        try await stage.press(.escape)
        #expect(stage.shows == kind.old && !stage.isEditing && document.edits.isEmpty)
        #expect(stage.undoTitle == "–")
    }
}

/// What else the same fields kept to before they were told of an Undo (#1055), and still do.
@MainActor
@Suite("What is typed in the Logbook's conditions, and a day's car", .serialized)
struct ConditionsFieldTypingTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    /// Two sessions, or two days, of which one is on show.
    @MainActor @Observable final class Shown {
        var sessions = [ConditionsFieldTypingTests.session("Old"), ConditionsFieldTypingTests.session("Old too")]
        var days = [ConditionsFieldTypingTests.day("Old"), ConditionsFieldTypingTests.day("Old too")]
        var index = 0

        func save(_ session: LogbookEntry) {
            for place in sessions.indices where sessions[place].id == session.id { sessions[place] = session }
        }
        func save(_ day: TrackDay) {
            for place in days.indices where days[place].id == day.id { days[place] = day }
        }
    }

    private static func session(_ tyres: String) -> LogbookEntry {
        var session = LogbookEntry(
            file: .init(path: "/nowhere/\(tyres).csv", contentHash: tyres, byteCount: 1, importerID: "x"), date: nil)
        session.conditions.tyres = tyres
        return session
    }

    private static func day(_ car: String) -> TrackDay {
        TrackDay(date: Date(timeIntervalSince1970: 0), trackName: "Somewhere", car: car)
    }

    private struct ShownSession: View {
        let shown: Shown
        var body: some View { ConditionsEditor(entry: shown.sessions[shown.index], save: shown.save) }
    }

    private struct ShownDay: View {
        let shown: Shown
        var body: some View {
            TrackDayHeader(
                day: shown.days[shown.index], sessions: [], save: shown.save, addSessions: {}, remove: {})
        }
    }

    /// Another session or day chosen while words are being typed: they go to the one they were typed for (#758).
    @Test func whatIsTypedGoesToWhatItWasTypedFor() async throws {
        let shown = Shown()
        let session = try await FieldStage(ShownSession(shown: shown), undo: UndoManager(), field: 1)
        try await session.type("New")
        shown.index = 1
        try await session.settle()
        session.close()
        #expect(shown.sessions.map(\.conditions.tyres) == ["New", "Old too"])

        shown.index = 0
        let day = try await FieldStage(ShownDay(shown: shown), undo: UndoManager())
        try await day.type("New")
        shown.index = 1
        try await day.settle()
        day.close()
        #expect(shown.days.map(\.car) == ["New", "Old too"])
    }

    /// The air as shown is rounded: the same words typed again leave the reading as it was, and as looked up (#560).
    @Test func theAirTypedAsItIsShownIsNotRewritten() async throws {
        var session = Self.session("Old")
        session.conditions.ambientCelsius = 21.337
        session.conditions.lookedUp = [.air]
        let document = Stepped(session)
        let view = ConditionsEditor(entry: session) { new in document.edit("Type") { $0 = new } }
        let stage = try await FieldStage(view, undo: document.undo)
        defer { stage.close() }
        try await stage.type(stage.shows + " ")
        try await stage.pressReturn()
        try await stage.leave()
        #expect(document.value == session && document.edits.isEmpty)
    }
}
