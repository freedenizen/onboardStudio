import Foundation

/// One change of the Logbook's attribute mappings, as the rows it changed (#932): what Undo takes back.
///
/// Narrower than the `LogbookChange` it is made from, which holds whole sessions and the whole garage.
/// Written back, those would put everything else in them back too: a note, another car, a row mapped
/// since. A step writes a row only where it still says what the step left there.
public struct LogbookMappingStep: Sendable, Hashable {
    enum Level: Hashable, Sendable {
        case session(UUID)
        /// By its record, which a rename keeps. `isKept` is false for one that left the garage with its
        /// last row, for want of anything else to say: taking the step back puts that one in again.
        case car(UUID, name: String, isKept: Bool)
        case allSessions
    }

    struct Row: Hashable, Sendable {
        var level: Level
        var role: String
        var before: AttributeMapping
        var after: AttributeMapping
    }

    /// How the data is worked on at one level (#935), before and after. Taken back setting by setting and field
    /// by field, as rows are.
    struct Processing: Hashable, Sendable {
        var level: Level
        var before: DataProcessing
        var after: DataProcessing
    }

    var rows: [Row] = []
    var processings: [Processing] = []
    /// What the Edit menu calls it, the same whether it is taken back or made again.
    public internal(set) var name = LogbookEditName.changingMapping

    /// The mappings `change` changed. `cars` is the garage once it has been tidied after it.
    public init(_ change: LogbookChange, cars: [Car]) {
        for (id, pair) in change.entries {
            add(.session(id), pair.before?.ownMapping, pair.after?.ownMapping)
            add(.session(id), pair.before?.ownProcessing, pair.after?.ownProcessing)
        }
        if let garage = change.garage {
            let (old, new) = (garage.before ?? [], garage.after ?? [])
            for car in new + old.filter({ gone in !new.contains { $0.id == gone.id } }) {
                let level = Level.car(car.id, name: car.name, isKept: cars.contains { $0.id == car.id })
                let (before, after) = (old.first { $0.id == car.id }, new.first { $0.id == car.id })
                add(level, before?.attributeMappings, after?.attributeMappings)
                add(level, before?.processing, after?.processing)
            }
        }
        for (role, pair) in change.allSessionsMapping {
            rows.append(
                Row(
                    level: .allSessions, role: role, before: pair.before ?? AttributeMapping(),
                    after: pair.after ?? AttributeMapping()))
        }
        add(.allSessions, change.allSessionsFields?.before, change.allSessionsFields?.after)
        if rows.isEmpty, let named = LogbookEditName.processing(processings.map { ($0.before, $0.after) }) {
            name = named
        }
    }

    private mutating func add(_ level: Level, _ old: AttributeMappingTable?, _ new: AttributeMappingTable?) {
        let (old, new) = (old ?? AttributeMappingTable(), new ?? AttributeMappingTable())
        for role in Set(old.rows.keys).union(new.rows.keys) where old[role] != new[role] {
            rows.append(Row(level: level, role: role, before: old[role], after: new[role]))
        }
    }

    private mutating func add(_ level: Level, _ old: DataProcessing?, _ new: DataProcessing?) {
        let (old, new) = (old ?? DataProcessing(), new ?? DataProcessing())
        if old != new { processings.append(Processing(level: level, before: old, after: new)) }
    }

    public var isEmpty: Bool { rows.isEmpty && processings.isEmpty }
}

/// What is set at one level now, and where it is written.
private struct LevelNow {
    var place: LogbookMappingPlace
    var mapping: AttributeMappingTable
    var processing: DataProcessing
}

extension Logbook {
    /// Takes back what of `step` is still as the step left it, and returns what that changed. A row
    /// written since, a session taken out and a car made one with another are left as they are.
    public func takeBack(_ step: LogbookMappingStep, defaults: UserDefaults = .standard) throws -> LogbookChange {
        var cars = cars()
        var edits: [LogbookMappingEdit] = []
        for row in step.rows {
            guard let now = level(row.level, cars: cars, defaults), now.mapping[row.role] == row.after else {
                continue
            }
            try bringBack(row.level, to: &cars)
            edits.append(LogbookMappingEdit(at: now.place, rows: [row.role: row.before]))
        }
        for row in step.processings {
            guard let now = level(row.level, cars: cars, defaults) else { continue }
            let edit = LogbookMappingEdit(at: now.place, from: row.after, to: row.before)
            guard edit.edited(now.processing) != now.processing else { continue }
            try bringBack(row.level, to: &cars)
            edits.append(edit)
        }
        return try changeMappings(edits, defaults: defaults)
    }

    /// What a level says now; `nil` for a session or a car that is no more.
    private func level(_ level: LogbookMappingStep.Level, cars: [Car], _ defaults: UserDefaults) -> LevelNow? {
        switch level {
        case .session(let id):
            return entry(id: id).map {
                LevelNow(place: .session(id), mapping: $0.ownMapping, processing: $0.ownProcessing)
            }
        case .car(let id, let name, let isKept):
            let car = cars.first { $0.id == id } ?? (isKept ? nil : Garage.car(named: name, in: cars))
            guard car != nil || !isKept else { return nil }
            let now = car ?? Car(name: name)
            return LevelNow(place: .car(now.name), mapping: now.attributeMappings, processing: now.processing)
        case .allSessions:
            return LevelNow(place: .allSessions, mapping: .inSettings(defaults), processing: .inSettings(defaults))
        }
    }

    /// Puts a car that left the garage with its last row in again: the same record as before, which the steps
    /// under this one know it by.
    private func bringBack(_ level: LogbookMappingStep.Level, to cars: inout [Car]) throws {
        guard case .car(let id, let name, _) = level, Garage.car(named: name, in: cars) == nil,
            !cars.contains(where: { $0.id == id })
        else { return }
        cars.append(Car(id: id, name: name))
        try saveCars(cars)
    }
}

/// The Undo of the Logbook's attribute mappings (#932): Edit ▸ Undo in the Attributes window at the
/// Logbook's levels.
///
/// A stack of its own, kept as long as the app runs. The Logbook window's comes and goes with that
/// window, and a step made with it closed was then on neither window's menu. A step here writes only its
/// own rows (`Logbook.takeBack`), and a step there leaves the mappings it did not change itself on every
/// session and car it writes (`Logbook.apply`). The exception is a session it takes out, by Undo of an
/// import or Redo of a removal: what was mapped for that session since goes with it.
@MainActor public final class LogbookMappingUndo {
    public var manager: UndoManager { steps }
    private let steps = LiveSteps()
    /// Takes a step back and returns the one that makes it again; `nil` when nothing was left of it.
    private let takeBack: @MainActor (LogbookMappingStep) throws -> LogbookMappingStep?

    public init(takeBack: @escaping @MainActor (LogbookMappingStep) throws -> LogbookMappingStep?) {
        self.takeBack = takeBack
        // Each change is a step, whatever else happens in the same turn of the run loop.
        steps.groupsByEvent = false
    }

    public func record(_ step: LogbookMappingStep) {
        guard !step.isEmpty else { return }
        manager.beginUndoGrouping()
        register(step)
        manager.endUndoGrouping()
    }

    private func register(_ step: LogbookMappingStep) {
        manager.registerUndo(withTarget: self) { undo in
            MainActor.assumeIsolated {
                // Registered while undoing, so it is Redo's.
                do {
                    guard var back = try undo.takeBack(step), !back.isEmpty else { return }
                    // An added field taken back is still the adding of it.
                    back.name = step.name
                    undo.register(back)
                } catch {
                    // The disk's fault, not the step's: the ones under it are not tried as well.
                }
                undo.steps.didSomething = true
            }
        }
        manager.setActionName(step.name)
    }
}

/// An undo manager that passes over the steps nothing is left of: their rows were written since, or their
/// session or car has gone. Undo does something, or there is nothing more to undo.
private final class LiveSteps: UndoManager {
    var didSomething = false

    override func undo() {
        repeat {
            didSomething = false
            super.undo()
        } while !didSomething && canUndo
    }

    override func redo() {
        repeat {
            didSomething = false
            super.redo()
        } while !didSomething && canRedo
    }
}
