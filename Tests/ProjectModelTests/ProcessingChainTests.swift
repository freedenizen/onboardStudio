import Foundation
import TelemetryKit
import Testing

@testable import ProjectModel

/// #935: what the Attributes window's Processing view shows at each level, and where it comes from. The fields
/// and columns are invented.
@Suite("How a session's data is worked on, as the window shows it (#935)")
struct ProcessingChainTests {
    typealias Fields = [CalculatedFieldSpec]

    static func field(_ name: String, _ expression: String = "speed", _ unit: String = "") -> CalculatedFieldSpec {
        CalculatedFieldSpec(name: name, expression: expression, unit: unit)
    }

    static let ofAll = [field("kph", "speed * 3.6", "km/h"), field("half", "rpm / 2")]
    static let ofCar = DataProcessing(
        resampleHertz: 25, smoothingSeconds: 0.5, calculatedFields: [field("kph", "speed * 2"), field("wired")])

    static let mappings = LogbookMappings(
        allSessions: AttributeMappingTable(), processing: DataProcessing(calculatedFields: ofAll),
        cars: [Car(name: "Red", processing: ofCar)])

    static func chain(
        _ scope: AttributeMappingScope = .session, _ own: DataProcessing = .init(), car: String = "red"
    ) -> ProcessingChain { mappings.processingChain(editing: scope, session: own, car: car) }

    // MARK: - The settings

    @Test func eachSettingSaysWhatIsInForceAndWhereItComesFrom() {
        let own = DataProcessing(deriveSpeedFromPosition: false, smoothingSeconds: 0)
        let session = Self.chain(.session, own)
        #expect(session.summary(of: .speed) == "Never · set here")
        #expect(session.summary(of: .heading) == "When the file has none · by default")
        #expect(session.summary(of: .resampling) == "25 Hz · from this car")
        #expect(session.summary(of: .smoothing) == "Off · set here, over \(Self.halfASecond) from this car")

        let car = Self.chain(.car, own)
        #expect(car.summary(of: .smoothing) == "\(Self.halfASecond) · set here")
        #expect(car.summary(of: .speed) == "When the file has none · by default", "a session's is not its car's")
        #expect(Self.chain(car: "").summary(of: .resampling) == "As recorded · by default")
    }

    static let halfASecond = ProcessingSetting.smoothing.name(of: 0.5)

    /// *Automatic* names what choosing it goes back to, whatever is set here.
    @Test func automaticIsWhatTheLevelsAboveComeTo() {
        let own = DataProcessing(resampleHertz: 0, smoothingSeconds: 2)
        #expect(Self.chain(.session, own).automatic(.resampling) == 25)
        #expect(Self.chain(.session, own).automatic(.smoothing) == 0.5)
        #expect(Self.chain(.session, own).automatic(.speed) == 1)
        #expect(Self.chain(.car).automatic(.resampling) == 0)
    }

    @Test func forAllSessionsThereAreTheFieldsAlone() {
        #expect(!Self.chain(.global).hasSettings)
        #expect(Self.chain(.car).hasSettings && Self.chain(.session).hasSettings)
        #expect(Self.chain(.global).own == DataProcessing(calculatedFields: Self.ofAll))
    }

    /// What no level sets is read as `takeProcessing(_:)` reads it, and what the view says is that.
    @Test(arguments: ProcessingSetting.allCases)
    func theDefaultIsWhatAFileIsReadWith(_ setting: ProcessingSetting) {
        let said = setting.setting(setting.usual, in: DataProcessing())
        #expect(DataProcessingTests.settings(said) == DataProcessingTests.settings(DataProcessing()))
    }

    @Test(arguments: ProcessingSetting.allCases)
    func aSettingIsWrittenAloneAndTakenBack(_ setting: ProcessingSetting) {
        let old = Self.ofCar
        for value in setting.choices(with: nil) {
            let new = setting.setting(value, in: old)
            #expect(setting.value(in: new) == value)
            for other in ProcessingSetting.allCases where other != setting {
                #expect(other.value(in: new) == other.value(in: old))
            }
            #expect(new.calculatedFields == old.calculatedFields)
        }
        #expect(setting.value(in: setting.setting(nil, in: old)) == nil)
        #expect(setting.choices(with: nil).contains(0), "off, or as recorded, can be said")
    }

    /// A value from an imported garage is still there to choose, so opening the pop-up does not lose it.
    @Test func aValueThatIsNotOfferedIsStillListed() {
        #expect(ProcessingSetting.resampling.choices(with: 20) == [0, 10, 20, 25, 50])
        #expect(ProcessingSetting.smoothing.choices(with: 0.3) == ProcessingSetting.smoothing.choices(with: nil))
        #expect(ProcessingSetting.resampling.name(of: 20) == "20 Hz")
    }

    // MARK: - The fields

    @Test func fieldsOfTheLevelsAboveAreListedAfterItsOwn() {
        let fields = Self.chain(.session, DataProcessing(calculatedFields: [Self.field("mine")])).fields
        #expect(fields.map(\.spec.name) == ["mine", "kph", "wired", "half"])
        #expect(fields.map(\.origin) == [.here, .car, .car, .allSessions])
    }

    @Test func aFieldThatReplacesOneSaysWhichAndTheOneReplacedIsNotListed() throws {
        let fields = Self.chain(.session, DataProcessing(calculatedFields: [Self.field("kph", "speed * 4")])).fields
        #expect(fields.map(\.spec.name) == ["kph", "wired", "half"])
        let replaced = try #require(fields[0].replaced)
        #expect(replaced.origin == .car && replaced.spec.expression == "speed * 2")
        #expect(fields[1].replaced == nil)

        // The car's own replaces the one of all sessions, seen from the car and from its sessions.
        let sentence = "Replaces the one from all sessions: speed * 3.6 (km/h)"
        #expect(Self.chain(.car).fields.first?.replaced?.sentence == sentence)
        #expect(Self.chain(.session).fields.first?.replaced?.sentence == sentence)
        #expect(Self.chain(.global).fields.allSatisfy { $0.replaced == nil && $0.origin == .here })
    }

    /// The window cannot show other fields than the session is read with.
    @Test func whatIsListedIsWhatTheSessionIsReadWith() {
        let own = DataProcessing(calculatedFields: [Self.field("half", "rpm / 3"), Self.field("mine")])
        let entry = DataProcessingTests.entry("a", car: "Red", own)
        #expect(
            Set(Self.chain(.session, own).fields.map(\.spec))
                == Set(Self.mappings.processing(for: entry).calculatedFields))
    }

    // MARK: - Reading again

    /// The window reads the session on show again when how it is worked on changes, at any level.
    @Test func theSampleIsReadAgainWhenTheSessionsOwnChanges() {
        let plain = DataProcessingTests.entry("a", car: "Red")
        var smoothed = plain
        smoothed.ownProcessing = DataProcessing(smoothingSeconds: 1)
        let request = AttributeSampleRequest([plain], mappings: Self.mappings)
        #expect(request != AttributeSampleRequest([smoothed], mappings: Self.mappings))
        #expect(request != AttributeSampleRequest([plain], mappings: LogbookMappings()))
        #expect(request == AttributeSampleRequest([plain], mappings: Self.mappings))
    }
}

/// #935: a calculated field while it is typed.
@Suite("A calculated field as it is typed (#935)")
struct CalculatedFieldCheckTests {
    typealias Chain = ProcessingChainTests

    static func check(
        _ name: String, _ expression: String, changing original: CalculatedFieldSpec? = nil,
        own: [CalculatedFieldSpec] = [], has: ((ChannelRole) -> Bool)? = nil
    ) -> CalculatedFieldCheck {
        CalculatedFieldCheck(
            Chain.field(name, expression), changing: original,
            in: Chain.chain(.session, DataProcessing(calculatedFields: own)), has: has)
    }

    @Test func nothingTypedYetIsNoErrorAndCannotBeKept() {
        let blank = Self.check("", "")
        #expect(blank.nameProblem == nil && blank.expressionProblem == nil && !blank.isComplete)
        #expect(!Self.check("mine", " ").isComplete && !Self.check(" ", "speed").isComplete)
        #expect(Self.check("mine", "speed").isComplete)
    }

    @Test func spacesAroundWhatWasTypedAreNotKept() {
        #expect(Self.check(" mine ", " speed ").field == Chain.field("mine", "speed"))
    }

    @Test func anExpressionThatCannotBeReadKeepsItFromBeingAdded() {
        let check = Self.check("mine", "speed *")
        #expect(check.expressionProblem == "Something is missing at the end." && !check.isComplete)
    }

    @Test func aNameIsGivenOnceAtALevel() {
        let own = [Chain.field("mine"), Chain.field("other")]
        #expect(Self.check("mine", "rpm", own: own).nameProblem != nil)
        #expect(Self.check("mine", "rpm", changing: own[0], own: own).isComplete, "its own name")
        #expect(Self.check("other", "rpm", changing: own[0], own: own).nameProblem != nil)
        #expect(Self.check("Mine", "rpm", own: own).isComplete, "channels are told apart by case")
        #expect(Self.check("a]b", "rpm").nameProblem != nil)
    }

    @Test func replacingOneOfALevelAboveIsSaidAndAllowed() {
        let check = Self.check("kph", "speed * 4")
        #expect(check.replaced?.origin == .car && check.isComplete)
        #expect(Self.check("mine", "speed").replaced == nil)
    }

    @Test func aChannelTheFileDoesNotHaveIsSaidAndAllowed() {
        let has: (ChannelRole) -> Bool = { $0 == .speed }
        let check = Self.check("mine", "speed + rpm + [aux:wired] + [aux:Oil temp]", has: has)
        #expect(check.missing == ["rpm", "aux:Oil temp"], "the car has a field called wired")
        #expect(check.isComplete)
        #expect(Self.check("mine", "rpm").missing.isEmpty, "no file to ask")
    }

    @Test func aFieldIsKeptInItsPlaceAndRemovedAlone() {
        let own = DataProcessing(smoothingSeconds: 1, calculatedFields: [Chain.field("a"), Chain.field("b")])
        #expect(own.keeping(Chain.field("c"), for: own.calculatedFields[0]).calculatedFields.map(\.name) == ["c", "b"])
        #expect(own.keeping(Chain.field("c"), for: nil).calculatedFields.map(\.name) == ["a", "b", "c"])
        let removed = own.removing(Chain.field("a"))
        #expect(removed == DataProcessing(smoothingSeconds: 1, calculatedFields: [Chain.field("b")]))
    }
}
