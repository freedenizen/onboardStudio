import Foundation
import Testing

@testable import ProjectModel

/// #935: what a session is read with is one value, the attribute mapping and how its samples are worked on, and its
/// keys say which kept figures and which session in memory are from another.
@Suite("What a session of the Logbook is read with (#935)")
struct SessionReadingTests {
    static let mapping = AttributeMappingTable(["speed": AttributeMapping(sourceUnit: "km/h")])
    static let field = DataProcessingTests.field("kph", "speed * 3.6", "km/h")

    static func reading(_ processing: DataProcessing, _ mapping: AttributeMappingTable = .init()) -> SessionReading {
        SessionReading(mapping: mapping, processing: processing, loggers: [])
    }

    // MARK: - Nobody's Logbook is read again on updating

    @Test func withNothingSetTheKeysAreThoseOfTheBuildBefore() {
        #expect(SessionReading.asInTheFile.figuresKey.isEmpty && SessionReading.asInTheFile.key.isEmpty)
        let mapped = Self.reading(DataProcessing(), Self.mapping)
        #expect(mapped.figuresKey == Self.mapping.readingKey && mapped.key == Self.mapping.readingKey)
        // As that build wrote it on the entries of a Logbook.
        #expect(mapped.figuresKey == "426cb0b1905416df")
        // What says only what is so without it is nothing set.
        let usual = DataProcessing(
            deriveSpeedFromPosition: true, deriveHeadingFromPosition: true, resampleHertz: 0, smoothingSeconds: 0)
        #expect(Self.reading(usual).key.isEmpty)
        // Nor is one with everything set: these are the words of the build before, whatever a video's own key says.
        let set = DataProcessing(
            deriveSpeedFromPosition: false, deriveHeadingFromPosition: false, resampleHertz: 10, smoothingSeconds: 0.5)
        #expect(Self.reading(set).figuresKey == "+speed,heading,hz10.0,s0.5")
        #expect(Self.reading(DataProcessing(deriveSpeedFromPosition: false)).key == "+speed")
        #expect(Self.reading(DataProcessing(calculatedFields: [Self.field])).figuresKey.isEmpty)
    }

    @Test func noSessionOfAnEarlierBuildIsDue() {
        var (plain, mapped) = (LogbookMappingsTests.entry("a", car: "Red"), LogbookMappingsTests.entry("b"))
        mapped.ownMapping = Self.mapping
        mapped.figuresMappingKey = "426cb0b1905416df"
        plain.figuresMappingKey = nil
        let mappings = LogbookMappings(allSessions: .init(), processing: .init(), cars: [Car(name: "Red")])
        #expect(mappings.due(in: [plain, mapped]).isEmpty)
        // Calculated fields for all sessions, and for the car, make nothing due either.
        let fields = DataProcessing(calculatedFields: [Self.field])
        let withFields = LogbookMappings(
            allSessions: .init(), processing: fields, cars: [Car(name: "Red", processing: fields)])
        #expect(withFields.due(in: [plain, mapped]).isEmpty)
    }

    // MARK: - What a change reaches

    @Test func eachSettingIsAnotherReadingOfTheFigures() {
        let readings = [
            DataProcessing(), DataProcessing(deriveSpeedFromPosition: false),
            DataProcessing(deriveHeadingFromPosition: false), DataProcessing(resampleHertz: 25),
            DataProcessing(resampleHertz: 50), DataProcessing(smoothingSeconds: 25),
            DataProcessing(smoothingSeconds: 0.5),
        ].flatMap { [Self.reading($0), Self.reading($0, Self.mapping)] }
        #expect(Set(readings.map(\.figuresKey)).count == readings.count)
        #expect(readings.allSatisfy { $0.key == $0.figuresKey })
    }

    @Test func aCalculatedFieldIsAnotherSessionAndNoOtherFigures() {
        let plain = DataProcessing(smoothingSeconds: 1)
        var (one, other) = (plain, plain)
        one.calculatedFields = [Self.field, DataProcessingTests.field("twice", "[aux:kph] * 2")]
        other.calculatedFields = one.calculatedFields.reversed()
        let keys = [plain, one, other].map { Self.reading($0) }
        #expect(Set(keys.map(\.figuresKey)).count == 1 && Set(keys.map(\.key)).count == 3)
    }

    /// A video times its laps on positions it smoothed: its figures are not the Logbook's with the same setting.
    @Test func aVideosOwnSmoothingIsNotTheLogbooks() {
        var video = DataInputSettings(smoothingSeconds: 1)
        let entry = LogbookMappingsTests.entry("a")
        let logbook = entry.readingSettings(Self.reading(DataProcessing(smoothingSeconds: 1)))
        #expect(logbook.positionsAsRecorded && !video.positionsAsRecorded)
        #expect(logbook.samplesKey == Self.reading(DataProcessing(smoothingSeconds: 1)).figuresKey)
        #expect(video.samplesKey != logbook.samplesKey)
        video.smoothingSeconds = 0
        #expect(video.samplesKey.isEmpty)
        // Nor are runs told apart by the same speed when none is worked out, nor the GPS rated without a field.
        let others = [DataProcessing(deriveSpeedFromPosition: false), DataProcessing(calculatedFields: [Self.field])]
        for processing in others {
            var own = DataInputSettings()
            own.takeProcessing(processing)
            #expect(!own.readsAlikeAsRecorded && own.samplesKey != Self.reading(processing).figuresKey)
            own.followsLogbookProcessing = true
            #expect(own.samplesKey == Self.reading(processing).figuresKey)
        }
        video.deriveHeadingFromPosition = false
        #expect(video.readsAlikeAsRecorded, "a heading is no part of either")
    }

    /// The document says nothing of it, so none of an earlier build's reads another way.
    @Test func aVideosPositionsAreNotSaidToBeAsRecorded() throws {
        var settings = DataInputSettings(smoothingSeconds: 1)
        settings.positionsAsRecorded = true
        let data = try JSONEncoder().encode(settings)
        #expect(try !#require(String(bytes: data, encoding: .utf8)).contains("ositionsAsRecorded"))
        #expect(try !JSONDecoder().decode(DataInputSettings.self, from: data).positionsAsRecorded)
    }

    @Test func eachSessionHasItsOwnAndTheRestTheirCars() {
        let mappings = LogbookMappings(
            allSessions: Self.mapping, processing: DataProcessing(calculatedFields: [Self.field]),
            cars: [Car(name: "Red", processing: DataProcessing(smoothingSeconds: 2))])
        let entries = [
            DataProcessingTests.entry("a", car: "Red"), DataProcessingTests.entry("b", car: "red "),
            DataProcessingTests.entry("c", car: "Red", DataProcessing(smoothingSeconds: 0)),
            DataProcessingTests.entry("d"),
        ]
        let (keys, figures) = (mappings.readingKeys(of: entries), mappings.figuresKeys(of: entries))
        for entry in entries {
            #expect(keys[entry.id] == mappings.reading(for: entry).key)
            #expect(figures[entry.id] == mappings.reading(for: entry).figuresKey)
        }
        #expect(figures[entries[0].id] == figures[entries[1].id] && figures[entries[0].id] != figures[entries[2].id])
        #expect(figures[entries[2].id] == figures[entries[3].id] && figures[entries[3].id] == Self.mapping.readingKey)
        #expect(Set(mappings.due(in: entries).keys) == Set(entries.map(\.id)))
    }

    /// What is in memory of a session, and what was made of it, goes with any change of its reading: of a calculated
    /// field too, which leaves the figures alone.
    @Test func aChangeReachesTheSessionsItIsInForceFor() {
        let entries = [DataProcessingTests.entry("a", car: "Red"), DataProcessingTests.entry("b")]
        func mappings(_ car: DataProcessing) -> LogbookMappings {
            LogbookMappings(allSessions: .init(), processing: .init(), cars: [Car(name: "Red", processing: car)])
        }
        var readings = LogbookReadings()
        #expect(readings.reached(in: entries, by: mappings(.init())).isEmpty)
        let fields = DataProcessing(calculatedFields: [Self.field])
        #expect(readings.reached(in: entries, by: mappings(fields)) == [entries[0].id])
        #expect(mappings(fields).due(in: entries).isEmpty)
        #expect(readings.reached(in: entries, by: mappings(fields)).isEmpty)
        let smoothed = DataProcessing(smoothingSeconds: 1, calculatedFields: [Self.field])
        #expect(readings.reached(in: entries, by: mappings(smoothed)) == [entries[0].id])
        #expect(Array(mappings(smoothed).due(in: entries).keys) == [entries[0].id])
    }
}
