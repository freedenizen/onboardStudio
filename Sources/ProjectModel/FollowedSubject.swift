import Foundation

extension Garage {
    /// A car given another name everywhere (`Logbook.renameCar`), or that taken back.
    public struct Renaming: Hashable, Sendable {
        public var old: String
        public var new: String
        /// Whether `new` was another car's name, so that the two became one.
        public var madeOne: Bool
        /// Whether it is Undo of it: from `new` to `old`.
        public var isTakenBack = false

        public init(_ old: String, to new: String, madeOne: Bool) {
            self.old = old
            self.new = new
            self.madeOne = madeOne
        }

        var reversed: Renaming {
            var other = self
            other.isTakenBack.toggle()
            return other
        }
    }

    /// What renaming `old` came to in the logbook that was as `before`; `new` is the name `renameCar`
    /// gave back. `nil` when nothing was renamed.
    public static func renaming(_ old: String, to new: String, in before: LogbookChange.Snapshot) -> Renaming? {
        let old = old.trimmingCharacters(in: .whitespaces)
        guard old != new else { return nil }
        let names = before.entries.map(\.car) + before.days.map(\.car) + before.cars.map(\.name)
        return Renaming(old, to: new, madeOne: !same(old, new) && names.contains { same($0, new) })
    }
}

/// The session or the car the Attributes window is about (#932), followed through the names its car is
/// given, whether or not the window is open.
///
/// Told of each renaming rather than left to compare two readings of the garage: when two cars made one
/// are parted again, only what came from the one goes back to it, and the garage does not say which that is.
public struct FollowedSubject: Hashable, Sendable {
    public private(set) var subject: AttributeSubject?
    /// Counts the driver's choices of what to map; 0 until there is one, or one is restored.
    public private(set) var choice = 0
    /// Counts the cars and sessions it has been about. Unlike `choice`, being opened on the same one again does not
    /// count, nor does its car's new name: what is half typed for it stays (#935).
    public private(set) var turn = 0
    /// The cars it came through that were made one with another, the last at the end.
    private var cameFrom: [Garage.Renaming] = []
    /// Renamings from before the subject of the last launch was restored.
    private var missed: [Garage.Renaming] = []

    public init() {}

    /// The driver chose another level in the window, where `subject` is what the sidebar names. Going from
    /// level to level of the same car is no choice of another: Undo of cars made one still goes back.
    public mutating func chooseLevel(of subject: AttributeSubject) {
        if !isAbout(subject) { choose(subject) }
    }

    private func isAbout(_ subject: AttributeSubject) -> Bool {
        guard let now = self.subject else { return false }
        return now.sessionID == subject.sessionID && Garage.same(now.car ?? "", subject.car ?? "")
    }

    /// The driver opened the window on `subject`.
    public mutating func choose(_ subject: AttributeSubject) {
        if !isAbout(subject) { turn += 1 }
        self.subject = subject
        choice += 1
        cameFrom = []
        missed = []
    }

    /// What the window was about when the app was last open, unless something has been chosen since.
    public mutating func restore(_ subject: AttributeSubject?) {
        guard choice == 0 else { return }
        self.subject = subject
        choice = 1
        for renaming in missed { follow(renaming) }
        missed = []
    }

    public mutating func follow(_ renaming: Garage.Renaming) {
        guard choice > 0 else {
            missed.append(renaming)
            return
        }
        guard let car = subject?.car else { return }
        if !renaming.isTakenBack {
            guard Garage.same(car, renaming.old) else { return }
            if renaming.madeOne { cameFrom.append(renaming) }
            subject = subject?.inCar(renaming.new)
        } else if Garage.same(car, renaming.new) {
            if renaming.madeOne {
                // The car it was made one with stays, and so does what was that car's already.
                guard cameFrom.last == renaming.reversed else { return }
                cameFrom.removeLast()
            }
            subject = subject?.inCar(renaming.old)
        }
    }

    /// Remembers the car the session names now. Not while the level chosen has gone: which it was is what
    /// the window has to say. Nor the car of a session taken out, which comes back with Undo.
    public mutating func keep(_ place: AttributeWindowPlace) {
        guard place.scope != nil, let now = place.subject, now != subject, now.sessionID == subject?.sessionID
        else { return }
        if !Garage.same(now.car ?? "", subject?.car ?? "") { cameFrom = [] }
        subject = now
    }
}

extension AttributeSubject {
    fileprivate func inCar(_ name: String) -> AttributeSubject {
        switch self {
        case .session(let id, _): .session(id, car: name)
        case .car: .car(name)
        }
    }
}
