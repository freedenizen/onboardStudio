import Foundation
import Importers
import MediaKit
import ProjectModel
import TelemetryKit
import Testing

@testable import OnboardStudioApp

/// #992 in the Logbook itself: edges a circuit's photo was not clear enough for, one of its sessions having lost its
/// laps, are measured again in the same run of the app as soon as that session would be read otherwise.
@MainActor
@Suite("Edges the Logbook measures again (#992)", .serialized)
struct EdgesMeasuredAgainTests {
    init() throws { try AppTestSupport.requireOwnFolders() }

    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures")
    let directory = FileManager.default.temporaryDirectory.appending(path: "edges-again-\(UUID().uuidString)")
    let model = LogbookModel.shared
    /// The day these sessions are on, which no other suite's are: one with no date is put on today's day, with whatever
    /// else is on it.
    static let date = Date(timeIntervalSince1970: 992 * 86_400)

    /// The invented session at a circuit, with bytes of its own; without the laps its logger counted, as a file
    /// that was cut short may be.
    func write(_ name: String, hasLaps: Bool = true) throws -> URL {
        let text = try String(
            contentsOf: Self.fixtures.appending(path: ".circuit/coaching-laps-at-circuit.csv"), encoding: .utf8)
        var lines = text.components(separatedBy: .newlines)
        if !hasLaps {
            let lap = try #require(
                lines.first { $0.hasPrefix("Time,") }?.components(separatedBy: ",").firstIndex(of: "Lap"))
            lines = lines.filter { !$0.hasPrefix("# Lap") }.map { line in
                var cells = line.components(separatedBy: ",")
                if !line.hasPrefix("#"), cells.count > lap { cells.remove(at: lap) }
                return cells.joined(separator: ",")
            }
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try (["# \(directory.path) \(name)"] + lines).joined(separator: "\n").write(
            to: url, atomically: false, encoding: .utf8)
        return url
    }

    /// The `place`th session added, a minute after the one before and with a slower best lap: of two that are alike in
    /// those, nothing says which is the newest, or which the edges are measured along.
    func add(_ file: URL, at circuit: Circuit, place: Double) throws -> LogbookEntry {
        var entry = try LogbookEntry.make(
            session: FormatDetector.importSession(at: file), file: file, importerID: "racerender-csv",
            circuitID: circuit.id, car: "Red")
        entry.added = Date().addingTimeInterval(60 * place)
        entry.bestLap = entry.bestLap.map { $0 + place }
        entry.trackDayID = try AppLogbook.shared.day(on: Self.date, circuitID: circuit.id, car: "Red").id
        try AppLogbook.shared.save(entry)
        return entry
    }

    /// What is remembered of the circuit's edges once it says `isDone`.
    func note(of key: String, _ what: Comment, once isDone: (EdgeNote) -> Bool) async throws -> EdgeNote {
        var note: EdgeNote?
        for _ in 0..<1200 {
            note = AerialPhotoStore.app.edgeNotes()?[key]
            if !model.isMeasuringEdges, let note, isDone(note) { return note }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("\(what): \(String(describing: note))")
        throw CancellationError()
    }

    /// Every suite has the one Logbook, and what the model has read of it: nothing of these sessions stays in either.
    func cleanUp() {
        let (logbook, photos) = (AppLogbook.shared, AerialPhotoStore.app)
        let own = logbook.entries().filter { $0.file.path.hasPrefix(directory.path) }
        let ids = Set(own.map(\.id))
        for id in ids { try? logbook.remove(id: id) }
        for day in Set(own.compactMap(\.trackDayID)) where !logbook.entries().contains(where: { $0.trackDayID == day })
        {
            try? logbook.removeDay(id: day)
        }
        for key in Set(own.map(LogbookFilter.circuitKey(of:))) {
            try? photos.setEdgeNote(nil, for: key)
            model.edgesAttempted = model.edgesAttempted.filter { !$0.key.hasPrefix("\(key)|") }
        }
        for circuit in Set(own.compactMap(\.circuitID)) {
            for name in ["\(TrackDefinition.slug(circuit)).json", photos.record(for: circuit)?.picture].compactMap(
                \.self)
            {
                try? FileManager.default.removeItem(at: photos.directory.appending(path: name))
            }
            #expect(photos.record(for: circuit) == nil)
        }
        model.edgeLaps.forget(from: ids)
        for id in ids {
            model.sessions[id] = nil
            model.sessionLines.note(nil, for: id)
        }
        AerialPhotos.shared.readRecords()
        model.reload()
        try? FileManager.default.removeItem(at: directory)
        #expect(!model.entries.contains { ids.contains($0.id) } && !ids.isEmpty)
        // A day of theirs stays only with another suite's session on it (#1073).
        let kept = model.days.filter { day in own.contains { $0.trackDayID == day.id } }
        #expect(kept.allSatisfy { day in model.entries.contains { $0.trackDayID == day.id } })
    }

    @Test func aSessionWithoutItsLapsIsTriedAgainWithAnotherMappingAndAnotherFile() async throws {
        defer { cleanUp() }
        let (whole, cut) = (try write("whole.csv"), try write("cut.csv"))
        let circuit = try #require(CircuitCatalog.identify(try FormatDetector.importSession(at: whole))).circuit
        // A photo that shows nothing of the road, over the whole place and more.
        let (north, east) = (0.05, 0.05)
        let box = try #require(
            GeoBox(
                west: circuit.longitude - east, south: circuit.latitude - north, east: circuit.longitude + east,
                north: circuit.latitude + north))
        try AerialPhotoStore.app.save(
            AerialPhotoRecord(circuit: circuit.id, asked: box),
            picture: Data(contentsOf: Self.fixtures.appending(path: ".aerial/blank.png")), extent: box)
        AerialPhotos.shared.readRecords()

        let (first, second) = (try add(whole, at: circuit, place: 1), try add(cut, at: circuit, place: 2))
        _ = try write("cut.csv", hasLaps: false)
        model.reload()
        let key = LogbookFilter.circuitKey(of: first)
        let tried = try await note(of: key, "not measured without the laps") { !$0.missing.isEmpty }
        #expect(tried.missing.map(\.session) == [second.id] && tried.missing.first?.tried?.mappingKey.isEmpty == true)

        // Another mapping, which does not bring the laps back either: tried with it, once.
        model.changeMappings([
            LogbookMappingEdit(at: .session(second.id), rows: ["throttle": AttributeMapping(source: "Brake")])
        ])
        let mapped = try await note(of: key, "not measured again with another mapping") {
            $0.missing.first?.tried?.mappingKey.isEmpty == false
        }
        #expect(mapped.missing.map(\.session) == [second.id])
        #expect(await model.nextEdges() == nil, "due again for nothing")

        // The whole file at the same place.
        _ = try write("cut.csv")
        model.reload()
        let settled = try await note(of: key, "not measured again with the whole file") { $0.missing.isEmpty }
        #expect(settled.refusal != nil)
        #expect(await model.nextEdges() == nil, "due again for nothing")

        // One whose file is away when it is added, and which the app has not read either: tried once it is back.
        let late = try add(try write("late.csv"), at: circuit, place: 3)
        try FileManager.default.removeItem(at: directory.appending(path: "late.csv"))
        model.reload()
        let away = try await note(of: key, "not measured with the new session") { !$0.missing.isEmpty }
        #expect(away.missing == [.init(session: late.id, tried: nil)])
        _ = try write("late.csv")
        model.reload()
        _ = try await note(of: key, "not measured again with the file back") { $0.missing.isEmpty }
    }
}
