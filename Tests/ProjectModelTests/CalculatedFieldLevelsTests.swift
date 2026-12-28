import Foundation
import Testing

@testable import ProjectModel
@testable import TelemetryKit

/// #935: calculated fields are worked out one after another, so of those that several levels set each has to come
/// after what it reads, or it is no channel at all. The fields and columns here are invented.
@Suite("Calculated fields of several levels (#935)")
struct CalculatedFieldLevelsTests {
    static func field(_ name: String, _ expression: String) -> CalculatedFieldSpec {
        DataProcessingTests.field(name, expression)
    }

    static func fields(_ fields: CalculatedFieldSpec...) -> DataProcessing { DataProcessing(calculatedFields: fields) }

    static let wheel = field("wheel", "[obd:wheel] / 10")
    static let kphOfWheel = field("kph", "[aux:wheel] * 3.6")
    static let kphOfSpeed = field("kph", "speed * 3.6")

    /// The fields that are channels once a file with a speed and a wheel's is read, with their first value.
    static func worked(_ processing: DataProcessing, extra: [String: Double] = [:]) -> [String: Double] {
        func channel(_ role: ChannelRole, _ value: Double) -> Channel {
            Channel(role: role, name: "", unit: .custom(""), times: [0, 1], values: [value, value])
        }
        var session = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [channel(.speed, 10), channel(.obd("wheel"), 200)] + extra.map { channel(.aux($0), $1) })
        let columns = Set(extra.keys)
        var settings = DataInputSettings()
        settings.takeProcessing(processing)
        for spec in settings.calculatedFields {
            try? session.addCalculatedField(
                CalculatedField(name: spec.name, expression: spec.expression, unit: spec.unit))
        }
        let names = Set(settings.calculatedFields.map(\.name)).union(columns)
        return Dictionary(
            uniqueKeysWithValues: names.compactMap { name in
                session[.aux(name)]?.values.first.map { (name, $0) }
            })
    }

    // MARK: - The order they are worked out in

    @Test func aFieldThatReplacesAnotherComesAfterWhatItReadsOfItsOwnLevel() {
        let mappings = LogbookMappings(allSessions: .init(), processing: Self.fields(Self.kphOfSpeed), cars: [])
        // However the session lists its two.
        for own in [Self.fields(Self.wheel, Self.kphOfWheel), Self.fields(Self.kphOfWheel, Self.wheel)] {
            let inForce = mappings.processing(for: DataProcessingTests.entry("a", own))
            #expect(inForce.calculatedFields == [Self.wheel, Self.kphOfWheel])
            #expect(Self.worked(inForce) == ["wheel": 20, "kph": 72])
        }
    }

    @Test func aChainOfThreeAcrossTheLevelsIsWorkedOutFromItsEnd() {
        let (last, middle) = (Self.field("last", "[aux:middle] + 1"), Self.field("middle", "[aux:first] * 2"))
        let first = Self.field("first", "speed")
        let mappings = LogbookMappings(
            allSessions: .init(), processing: Self.fields(last, Self.kphOfSpeed),
            cars: [Car(name: "Red", processing: Self.fields(middle))])
        let entry = DataProcessingTests.entry("a", car: "Red", Self.fields(first))
        let inForce = mappings.processing(for: entry)
        #expect(inForce.calculatedFields == [Self.kphOfSpeed, first, middle, last])
        #expect(Self.worked(inForce) == ["kph": 36, "first": 10, "middle": 20, "last": 21])
    }

    @Test func fieldsThatReadNoOtherStayAsListed() {
        let above = Self.fields(Self.field("c", "1"), Self.field("a", "speed"), Self.field("wrong", "1 +"))
        let own = Self.fields(Self.field("b", "2"), Self.field("a", "3"))
        #expect(own.filled(from: above).calculatedFields.map(\.name) == ["c", "a", "wrong", "b"])
    }

    @Test func aRingStaysAsListedAndWhatReadsItComesAfter() {
        let ring = [Self.field("a", "[aux:b] + 1"), Self.field("b", "[aux:a] + 1")]
        let reader = Self.field("reader", "[aux:b] * 2")
        let inForce = Self.fields(ring[0], ring[1]).filled(from: Self.fields(reader, Self.kphOfSpeed))
        #expect(inForce.calculatedFields == [Self.kphOfSpeed, ring[0], ring[1], reader])
        // Nothing to begin from: none of them is a channel, and the others are not touched by it.
        #expect(Self.worked(inForce) == ["kph": 36])
        // Where the file has a column of the name, the first of the ring reads that.
        #expect(Self.worked(inForce, extra: ["b": 5]) == ["kph": 36, "a": 6, "b": 7, "reader": 14])
    }

    @Test func aFieldThatReadsItsOwnNameReadsTheFilesChannel() {
        let scaled = Self.field("boost", "[aux:boost] / 10")
        let inForce = Self.fields(scaled, Self.field("half", "[aux:boost] / 2")).filled(from: DataProcessing())
        #expect(Self.worked(inForce, extra: ["boost": 100]) == ["boost": 10, "half": 5])
    }

    // MARK: - Two cars made one, and an imported garage

    @Test func aCarsOwnFieldsStillWorkWhenAnotherIsMadeOneWithIt() throws {
        let logbook = LogbookMappingsTests.scratch("merge")
        defer { try? FileManager.default.removeItem(at: logbook.directory) }
        let own = Self.fields(Self.wheel, Self.kphOfWheel)
        try logbook.saveCars([
            Car(name: "Red", processing: own), Car(name: "Rosso", processing: Self.fields(Self.kphOfSpeed)),
        ])
        for (hash, car) in [("a", "Red"), ("b", "Rosso")] {
            try logbook.save(LogbookMappingsTests.entry(hash, car: car))
        }
        let before = logbook.snapshot()
        let name = try logbook.renameCar("Rosso", to: "Red")
        #expect(logbook.cars().map(\.processing) == [own])
        #expect(Self.worked(logbook.cars()[0].processing) == ["wheel": 20, "kph": 72])

        // Parted by Undo and made one by Redo.
        let merge = LogbookChange(
            from: before, to: logbook.snapshot(), renaming: Garage.renaming("Rosso", to: name, in: before))
        let parted = try logbook.apply(merge.reversed)
        #expect(logbook.cars().count == 2)
        try logbook.apply(parted.reversed)
        #expect(logbook.cars().map(\.processing) == [own])
    }

    @Test func aCarsOwnFieldsStillWorkWhenAGarageIsImported() throws {
        let (source, target) = (LogbookMappingsTests.scratch("out"), LogbookMappingsTests.scratch("in"))
        let folder = LogbookMappingsTests.scratch("folder").directory
        defer {
            for url in [source.directory, target.directory, folder] { try? FileManager.default.removeItem(at: url) }
        }
        let double = Self.field("double", "[aux:kph] * 2")
        try source.save(LogbookMappingsTests.entry("a", car: "Red"))
        try source.saveCars([Car(name: "Red", processing: Self.fields(Self.kphOfSpeed, double))])
        try LogbookTransfer.export(source.entries(), cars: source.cars(), to: folder)
        try target.saveCars([Car(name: "red", processing: Self.fields(Self.wheel, Self.kphOfWheel))])
        try LogbookTransfer.import(from: folder, into: target)
        let car = try #require(target.cars().first)
        #expect(car.processing.calculatedFields == [Self.wheel, Self.kphOfWheel, double])
        #expect(Self.worked(car.processing) == ["wheel": 20, "kph": 72, "double": 144])
    }

    // MARK: - Taking a change back

    @Test func aRenamingIsTakenBackWholeOrNotAtAll() {
        let (a, b, x) = (Self.field("a", "1"), Self.field("b", "2"), Self.field("x", "2"))
        let (before, after) = (Self.fields(a, b), Self.fields(a, x))
        // With another added since, in its place.
        let added = Self.fields(a, x, Self.field("c", "3"))
        #expect(added.changing(after, to: before) == Self.fields(a, b, Self.field("c", "3")))
        // Edited since under its new name: it stays, and the old one does not come back beside it.
        let edited = Self.fields(a, Self.field("x", "9"))
        #expect(edited.changing(after, to: before) == edited)
        // The old name taken by another since: that one stays, and so does the renamed.
        let taken = Self.fields(a, x, Self.field("b", "7"))
        #expect(taken.changing(after, to: before) == taken)
    }

    @Test func aFieldPutBackBeforeOneItReadsIsStillWorkedOut() {
        let before = Self.fields(Self.kphOfWheel)
        // Taken away; then a field it reads came in.
        let since = Self.fields(Self.field("other", "1"), Self.wheel)
        let back = since.changing(DataProcessing(), to: before)
        #expect(back.calculatedFields.map(\.name) == ["kph", "other", "wheel"])
        #expect(Self.worked(back.filled(from: DataProcessing())) == ["other": 1, "wheel": 20, "kph": 72])
    }
}
