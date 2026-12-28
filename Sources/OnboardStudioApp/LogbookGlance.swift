import Foundation
import ProjectModel

/// What a video needs of the Logbook after every compile (#930), without reading its files each time: the
/// Logbook as its window has it, or, while no window has read it, what was read from disk the first time.
/// Whatever writes to the Logbook reads the whole of it afterwards (`LogbookModel.reload`), which ends that.
/// Opening a video does not do so itself: that looks weather up, fetches photos and measures.
@MainActor
final class LogbookGlance {
    static let shared = LogbookGlance()
    private var readDays: [TrackDay]?
    private var readEntries: [UUID: LogbookEntry?] = [:]
    private var readCars: [Car]??

    /// The attribute mappings, for the videos that follow them (#933). `nil` when the garage cannot be read:
    /// what a car's sessions are mapped to is not known then, and a video keeps the copy it has.
    var mappings: LogbookMappings? {
        let model = LogbookModel.shared
        let cars: [Car]?
        if model.hasLoaded {
            cars = model.knowsCars ? model.cars : nil
        } else if let readCars {
            cars = readCars
        } else {
            cars = AppLogbook.shared.carsIfReadable()
            readCars = .some(cars)
        }
        return cars.map {
            LogbookMappings(allSessions: model.allSessionsMapping, processing: model.allSessionsProcessing, cars: $0)
        }
    }

    var days: [TrackDay] {
        if LogbookModel.shared.hasLoaded { return LogbookModel.shared.days }
        if let readDays { return readDays }
        let days = AppLogbook.shared.days()
        readDays = days
        return days
    }

    func entry(_ id: UUID) -> LogbookEntry? {
        if LogbookModel.shared.hasLoaded { return LogbookModel.shared.entries.first { $0.id == id } }
        if let read = readEntries[id] { return read }
        let entry = AppLogbook.shared.entry(id: id)
        readEntries[id] = .some(entry)
        return entry
    }
}
