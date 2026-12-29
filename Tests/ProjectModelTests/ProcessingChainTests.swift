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
        own: [CalculatedFieldSpec] = [], file: CalculatedFieldFile? = nil
    ) -> CalculatedFieldCheck {
        CalculatedFieldCheck(
            Chain.field(name, expression), changing: original,
            in: Chain.chain(.session, DataProcessing(calculatedFields: own)), file: file)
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

    @Test func aFieldIsKeptInItsPlaceAndRemovedAlone() {
        let own = DataProcessing(smoothingSeconds: 1, calculatedFields: [Chain.field("a"), Chain.field("b")])
        #expect(own.keeping(Chain.field("c"), for: own.calculatedFields[0]).calculatedFields.map(\.name) == ["c", "b"])
        #expect(own.keeping(Chain.field("c"), for: nil).calculatedFields.map(\.name) == ["a", "b", "c"])
        let removed = own.removing(Chain.field("a"))
        #expect(removed == DataProcessing(smoothingSeconds: 1, calculatedFields: [Chain.field("b")]))
    }
}

/// #935: what a field finds to read, said in its row and while it is typed. The files are invented.
@Suite("What a calculated field finds to read (#935)")
struct CalculatedFieldReadingTests {
    typealias Chain = ProcessingChainTests
    static let file = CalculatedFieldFile(name: "Noon", channels: [.speed, .aux("Oil temp"), .canbus("fan")])

    /// The notes of each field in force beside the car's, which has `kph` and `wired`.
    static func readings(
        _ own: [CalculatedFieldSpec], in file: CalculatedFieldFile? = file
    ) -> [String: CalculatedFieldReading] {
        Chain.chain(.session, DataProcessing(calculatedFields: own)).readings(in: file)
    }

    /// What building a session with these fields gives, by which what is said is held to what happens.
    static func built(_ own: [CalculatedFieldSpec]) -> TelemetrySession {
        let times = (0..<10).map(Double.init)
        let table = RawTable(
            info: SessionInfo(sourceFormat: "test"), times: times,
            columns: [
                RawColumn(name: "v", unit: .metersPerSecond, suggestedRole: .speed, values: times.map { $0 + 20 }),
                RawColumn(name: "Oil temp", unit: .celsius, suggestedRole: .aux("Oil temp"), values: times),
                RawColumn(name: "fan", unit: .none, suggestedRole: .canbus("fan"), values: times),
            ])
        let inForce = own.isEmpty ? [] : Chain.chain(.session, DataProcessing(calculatedFields: own)).allInForce
        var options = SessionBuilder.Options()
        options.calculatedFields = inForce.map {
            CalculatedField(name: $0.name, expression: $0.expression, unit: $0.unit)
        }
        return SessionBuilder.build(table, options: options)
    }

    @Test func aFieldThatFindsWhatItReadsHasNothingSaidOfIt() {
        let readings = Self.readings([Chain.field("mine", "speed + [aux:wired] + obd:fan"), Chain.field("two", "2")])
        #expect(readings["mine"] == CalculatedFieldReading() && readings["two"] == CalculatedFieldReading())
        #expect(readings["wired"] == CalculatedFieldReading(), "the car's")
    }

    @Test func aRingIsSaidOfEachFieldInIt() throws {
        let own = [Chain.field("a", "[aux:b] + 1"), Chain.field("b", "[aux:a] + 1"), Chain.field("c", "[aux:a] * 2")]
        let readings = Self.readings(own)
        #expect(
            readings["a"]?.notes == ["“a” and “b” read each other, and Noon has no column called “b” to start from."])
        #expect(
            readings["b"]?.notes == ["“a” and “b” read each other, and Noon has no column called “a” to start from."])
        #expect(readings["c"]?.notes == ["It reads “a”, which has no value in Noon."])
        let session = Self.built(own)
        #expect(["a", "b", "c"].allSatisfy { session[.aux($0)] == nil })
        // Known of the fields alone, with no file to ask.
        let unread = try #require(Self.readings(own, in: nil)["a"]?.notes.first)
        #expect(unread.contains("“a” and “b” read each other") && unread.contains("a column called “b”"))
        #expect(Self.readings([Chain.field("mine", "rpm")], in: nil)["mine"]?.notes.isEmpty == true)
    }

    /// The first of a ring reads the file's column, and the other the first.
    @Test func aRingThatTheFileStartsHasNothingSaidOfIt() {
        let own = [Chain.field("a", "[aux:Oil temp] + 1"), Chain.field("Oil temp", "[aux:a] + 1")]
        let readings = Self.readings(own)
        #expect(readings["a"]?.notes.isEmpty == true && readings["Oil temp"]?.notes.isEmpty == true)
        let session = Self.built(own)
        #expect(session[.aux("a")]?.values.first == 1 && session[.aux("Oil temp")]?.values.first == 2)
    }

    @Test func aFieldThatReadsItselfNeedsTheFilesColumn() {
        let corrects = CalculatedFieldCheckTests.check("Oil temp", "[aux:Oil temp] - 5", file: Self.file)
        #expect(corrects.reading == CalculatedFieldReading(replacesColumn: true) && corrects.isComplete)
        let mine = Chain.field("mine", "speed")
        let itself = CalculatedFieldCheckTests.check(
            "mine", "[aux:mine] * 2", changing: mine, own: [mine], file: Self.file)
        #expect(
            itself.reading.notes == ["This field reads itself, and Noon has no column called “mine” to start from."])
        #expect(itself.isComplete, "another file can have the column")
        #expect(Self.built([Chain.field("mine", "[aux:mine] * 2")])[.aux("mine")] == nil)
        #expect(Self.built([Chain.field("Oil temp", "[aux:Oil temp] - 5")])[.aux("Oil temp")]?.values.first == -5)
    }

    @Test func aFieldRenamedIsNotThereByItsOldName() {
        let old = Chain.field("old", "speed")
        let check = CalculatedFieldCheckTests.check("new", "[aux:old] * 2", changing: old, own: [old], file: Self.file)
        #expect(check.reading.notes == ["Noon has no “aux:old” to read, so this field has no value there."])
        // Unless a level above has one of that name, which is in force again.
        let own = Chain.field("wired", "speed * 9")
        let again = CalculatedFieldCheckTests.check("new", "[aux:wired]", changing: own, own: [own], file: Self.file)
        #expect(again.reading == CalculatedFieldReading())
    }

    @Test func whatAFieldReadIsMissedOnceItIsRemoved() {
        let own = DataProcessing(calculatedFields: [
            Chain.field("part", "speed / 2"), Chain.field("q", "[aux:part] / 2"),
        ])
        #expect(Self.readings(own.calculatedFields)["q"]?.notes.isEmpty == true)
        let left = own.removing(own.calculatedFields[0]).calculatedFields
        #expect(
            Self.readings(left)["q"]?.notes == ["Noon has no “aux:part” to read, so this field has no value there."])
        #expect(Self.built(left)[.aux("q")] == nil)
        // The one it reads can be there and be no use: its expression cannot be read.
        let broken = Self.readings([Chain.field("part", "speed /"), Chain.field("q", "[aux:part] / 2")])
        #expect(broken["part"] == nil && broken["q"]?.notes == ["It reads “part”, which has no value in Noon."])
        // Listed before what it reads, it is worked out after it all the same.
        #expect(Self.readings(own.calculatedFields.reversed())["q"] == CalculatedFieldReading())
        #expect(Self.built(own.calculatedFields.reversed())[.aux("q")] != nil)
    }

    @Test func aChannelNeededOnOneWayOfAnIfAloneLeavesAValueOnTheOther() {
        let notes = Self.readings([Chain.field("mine", "if(speed > 25, rpm, 0)")])["mine"]?.notes
        #expect(notes == ["Noon has no “rpm” to read, so this field has no value where it needs that."])
    }

    @Test func takingTheNameOfAColumnIsSaid() {
        #expect(CalculatedFieldCheckTests.check("Oil temp", "", file: Self.file).reading.replacesColumn, "by its name")
        #expect(Self.readings([Chain.field("Oil temp", "speed")])["Oil temp"]?.replacesColumn == true)
        #expect(Self.readings([Chain.field("mine", "speed")])["mine"]?.replacesColumn == false)
        // One with no value leaves the column where it is.
        let own = [Chain.field("Oil temp", "rpm")]
        #expect(Self.readings(own)["Oil temp"]?.replacesColumn == false)
        #expect(Self.built(own)[.aux("Oil temp")]?.values.first == 0)
    }

    /// The row and the sheet are one reading: the check says of a field what its row says once it is kept.
    @Test func theSheetSaysWhatTheRowWillSay() {
        let own = [Chain.field("a", "[aux:b] + 1"), Chain.field("d", "rpm")]
        for (name, expression) in [("b", "[aux:a] + 1"), ("Oil temp", "speed"), ("e", "[aux:d]"), ("f", "[aux:f]")] {
            let check = CalculatedFieldCheckTests.check(name, expression, own: own, file: Self.file)
            #expect(check.reading == Self.readings(own + [check.field])[name])
        }
    }

    /// The file is read as it is without its fields, whatever was worked out from it since.
    @Test func theFileIsItsChannelsBeforeTheFields() {
        let session = Self.built([Chain.field("mine", "speed"), Chain.field("Oil temp", "[aux:Oil temp] - 5")])
        let file = CalculatedFieldFile(name: "Noon", session: session)
        #expect(file.has(.speed) && file.has(.aux("Oil temp")) && file.has(.obd("fan")))
        #expect(!file.has(.aux("mine")) && !file.has(.aux("kph")) && !file.has(.lapDelta))
        #expect(!file.channels.contains(.aux("mine")) && file.channels.contains(.aux("Oil temp")))
    }

    // MARK: - Insert Channel

    @Test func theChannelsListedAreTheFilesAndTheOtherFields() {
        let file = CalculatedFieldFile(name: "Noon", channels: [.speed, .aux("Oil Temp [C]"), .aux("Oil temp")])
        let own = DataProcessing(calculatedFields: [Chain.field("mine"), Chain.field("Oil temp")])
        let listed = ReadableChannel.list(in: file, chain: Chain.chain(.session, own), typing: "mine")
        #expect(
            listed.map(\.role) == [
                .speed, .aux("Oil Temp [C]"), .aux("Oil temp"), .aux("kph"), .aux("wired"), .aux("half"),
            ])
        #expect(listed.map(\.reference).prefix(3) == ["speed", nil, "[aux:Oil temp]"])
        for reference in listed.compactMap(\.reference) { #expect(ExpressionFault.of(reference) == nil) }
        let fields = ReadableChannel.list(in: nil, chain: Chain.chain(.session, own), typing: nil)
        #expect(fields.first?.role == .aux("mine"), "the fields can be read with no file on show")
    }
}

extension ProcessingChain {
    /// What a session of the car that sets `own` is read with.
    fileprivate var allInForce: [CalculatedFieldSpec] {
        let entry = DataProcessingTests.entry("a", car: "Red", own)
        return ProcessingChainTests.mappings.processing(for: entry).calculatedFields
    }
}
