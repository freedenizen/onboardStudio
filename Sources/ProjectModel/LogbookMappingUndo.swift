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

    var rows: [Row] = []

    /// The mappings `change` changed. `cars` is the garage once it has been tidied after it.
    public init(_ change: LogbookChange, cars: [Car]) {
        for (id, pair) in change.entries {
            add(.session(id), pair.before?.ownMapping, pair.after?.ownMapping)
        }
        if let garage = change.garage {
            let (old, new) = (garage.before ?? [], garage.after ?? [])
            for car in new + old.filter({ gone in !new.contains { $0.id == gone.id } }) {
                add(
                    .car(car.id, name: car.name, isKept: cars.contains { $0.id == car.id }),
                    old.first { $0.id == car.id }?.attributeMappings,
                    new.first { $0.id == car.id }?.attributeMappings)
            }
        }
        for (role, pair) in change.allSessionsMapping {
            rows.append(
                Row(
                    level: .allSessions, role: role, before: pair.before ?? AttributeMapping(),
                    after: pair.after ?? AttributeMapping()))
        }
    }

    private mutating func add(_ level: Level, _ old: AttributeMappingTable?, _ new: AttributeMappingTable?) {
        let (old, new) = (old ?? AttributeMappingTable(), new ?? AttributeMappingTable())
        for role in Set(old.rows.keys).union(new.rows.keys) where old[role] != new[role] {
            rows.append(Row(level: level, role: role, before: old[role], after: new[role]))
        }
    }

    public var isEmpty: Bool { rows.isEmpty }
}

extension Logbook {
    /// Takes back what of `step` is still as the step left it, and returns what that changed. A row
    /// written since, a session taken out and a car made one with another are left as they are.
    public func takeBack(_ step: LogbookMappingStep, defaults: UserDefaults = .standard) throws -> LogbookChange {
        var cars = cars()
        var edits: [LogbookMappingEdit] = []
        for row in step.rows {
            let place: LogbookMappingPlace
            let now: AttributeMappingTable
            switch row.level {
            case .session(let id):
                guard let entry = entry(id: id) else { continue }
                (place, now) = (.session(id), entry.ownMapping)
            case .car(let id, let name, let isKept):
                let car = cars.first { $0.id == id } ?? (isKept ? nil : Garage.car(named: name, in: cars))
                guard car != nil || !isKept else { continue }
                (place, now) = (.car(car?.name ?? name), car?.attributeMappings ?? AttributeMappingTable())
            case .allSessions: (place, now) = (.allSessions, .inSettings(defaults))
            }
            guard now[row.role] == row.after else { continue }
            if case .car(let id, let name, _) = row.level, Garage.car(named: name, in: cars) == nil,
                !cars.contains(where: { $0.id == id })
            {
                // The same record as before, which the steps under this one know it by.
                cars.append(Car(id: id, name: name))
                try saveCars(cars)
            }
            edits.append(LogbookMappingEdit(at: place, rows: [row.role: row.before]))
        }
        return try changeMappings(edits, defaults: defaults)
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
                    guard let back = try undo.takeBack(step), !back.isEmpty else { return }
                    undo.register(back)
                } catch {
                    // The disk's fault, not the step's: the ones under it are not tried as well.
                }
                undo.steps.didSomething = true
            }
        }
        manager.setActionName(LogbookEditName.changingMapping)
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
