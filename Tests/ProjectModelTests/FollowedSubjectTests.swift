import Foundation
import Testing

@testable import ProjectModel

/// #932: the Attributes window stays with its car through every name the car is given, and never goes
/// on editing a car the driver did not choose.
@Suite("The Attributes window stays with its car (#932)")
struct FollowedSubjectTests {
    /// A logbook, its Undo of the garage as the Logbook window has it, and the subject told of each.
    final class Bench {
        let logbook = LogbookMappingsTests.scratch("followed")
        var followed = FollowedSubject()
        private(set) var ids: [String: UUID] = [:]

        init(_ cars: String...) throws {
            for car in cars {
                let entry = LogbookMappingsTests.entry(car, car: car)
                ids[car] = entry.id
                try logbook.save(entry)
                try logbook.addToGarage(car)
            }
        }

        func close() { try? FileManager.default.removeItem(at: logbook.directory) }

        func rename(_ old: String, to new: String) throws -> LogbookChange {
            let before = logbook.snapshot()
            let renaming = Garage.renaming(old, to: try logbook.renameCar(old, to: new), in: before)
            if let renaming { followed.follow(renaming) }
            return LogbookChange(from: before, to: logbook.snapshot(), renaming: renaming)
        }

        /// Returns the change to take back to do it again.
        func takeBack(_ change: LogbookChange) throws -> LogbookChange {
            let made = try logbook.apply(change.reversed)
            if let renaming = made.renaming { followed.follow(renaming) }
            return made
        }

        /// The car the window edits; `nil` when it says the car has gone.
        var car: String? {
            let place = AttributeWindowPlace(
                subject: followed.subject, scope: .car, carOfSession: { self.logbook.entry(id: $0)?.car },
                isKnownCar: { Garage.car(named: $0, in: self.logbook.cars()) != nil }, video: nil)
            guard case .logbook(.car(let name)) = place.level(inVideo: nil) else { return nil }
            return name
        }
    }

    @Test func aRenamedCarIsFollowedAndBackAgain() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        for subject in [AttributeSubject.car("red"), .session(try #require(bench.ids["Red"]), car: "Red")] {
            bench.followed.choose(subject)
            let rename = try bench.rename("Red", to: "Rosso")
            #expect(bench.car == "Rosso")
            let undone = try bench.takeBack(rename)
            #expect(bench.car == "Red")
            let again = try bench.takeBack(undone)
            #expect(bench.car == "Rosso")
            _ = try bench.takeBack(again)
        }
        bench.followed.choose(.car("Blue"))
        _ = try bench.rename("Red", to: "Rosso")
        #expect(bench.car == "Blue")
    }

    @Test func undoOfCarsMadeOneGoesBackToTheOneChosen() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        for subject in [AttributeSubject.car("Red"), .session(try #require(bench.ids["Red"]), car: "Red")] {
            bench.followed.choose(subject)
            let merge = try bench.rename("Red", to: "blue")
            #expect(bench.car == "Blue")
            let undone = try bench.takeBack(merge)
            #expect(bench.car == "Red")
            let again = try bench.takeBack(undone)
            #expect(bench.car == "Blue")
            _ = try bench.takeBack(again)
            #expect(bench.car == "Red")
        }
    }

    /// Whoever had the other car on show, or chose it once they were one, stays there.
    @Test func theCarItWasMadeOneWithIsNotLeft() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        bench.followed.choose(.car("Blue"))
        let first = try bench.rename("Red", to: "Blue")
        _ = try bench.takeBack(first)
        #expect(bench.car == "Blue")
        bench.followed.choose(.car("Red"))
        let second = try bench.rename("Red", to: "Blue")
        bench.followed.choose(.car("Blue"))
        _ = try bench.takeBack(second)
        #expect(bench.car == "Blue")
        // A session of the car that went back is not on show at the other's level.
        let third = try bench.rename("Red", to: "Blue")
        bench.followed.choose(.session(try #require(bench.ids["Red"]), car: "Blue"))
        _ = try bench.takeBack(third)
        #expect(bench.car == nil)
    }

    /// #935: a field half typed stays while the window is sent to what it is about already, or its car is renamed.
    @Test func beingOpenedOnTheSameAgainIsNoOtherTurn() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        let red = try #require(bench.ids["Red"])
        bench.followed.choose(.session(red, car: "Red"))
        let (turn, choice) = (bench.followed.turn, bench.followed.choice)
        bench.followed.choose(.session(red, car: "Red"))
        #expect(bench.followed.turn == turn && bench.followed.choice == choice + 1)
        _ = try bench.rename("Red", to: "Rosso")
        #expect(bench.car == "Rosso" && bench.followed.turn == turn)
        bench.followed.choose(.session(red, car: "Rosso"))
        #expect(bench.followed.turn == turn)
        for other in [AttributeSubject.car("Rosso"), .car("Blue"), .session(UUID(), car: "Blue")] {
            let before = bench.followed.turn
            bench.followed.choose(other)
            #expect(bench.followed.turn == before + 1)
        }
    }

    /// All Sessions and back to This Car is no choice of the other car.
    @Test func goingFromLevelToLevelIsNotChoosingTheOtherCar() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        let red = try #require(bench.ids["Red"])
        for (chosen, named) in [
            (AttributeSubject.car("Red"), AttributeSubject.car("Blue")),
            (.session(red, car: "Red"), .session(red, car: "Blue")),
        ] {
            bench.followed.choose(chosen)
            let merge = try bench.rename("Red", to: "Blue")
            for _ in 0..<2 { bench.followed.chooseLevel(of: named) }
            #expect(bench.car == "Blue")
            _ = try bench.takeBack(merge)
            #expect(bench.car == "Red")
        }
        // What the sidebar names is another when the one chosen has gone.
        bench.followed.chooseLevel(of: .car("Blue"))
        #expect(bench.followed.subject == .car("Blue"))
    }

    @Test func theSameTwoCarsMadeOneAgainAreFollowedAgain() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        for _ in 0..<2 {
            bench.followed.choose(.car("Red"))
            let merge = try bench.rename("Red", to: "Blue")
            #expect(bench.car == "Blue")
            _ = try bench.takeBack(merge)
            #expect(bench.car == "Red")
        }
    }

    @Test func aChainOfRenamesIsFollowedToItsEndAndBack() throws {
        let bench = try Bench("Red", "Blue", "Green")
        defer { bench.close() }
        bench.followed.choose(.car("Red"))
        let steps = [
            try bench.rename("Red", to: "Blue"), try bench.rename("Blue", to: "Azul"),
            try bench.rename("Azul", to: "Green"),
        ]
        #expect(bench.car == "Green")
        for (step, name) in zip(steps.reversed(), ["Azul", "Blue", "Red"]) {
            _ = try bench.takeBack(step)
            #expect(bench.car == name)
        }
    }

    /// The window's subject of the last launch is read when it first opens, which may be after a rename.
    @Test func aRenameBeforeTheWindowHasOpenedIsFollowed() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        _ = try bench.rename("Red", to: "Rosso")
        #expect(bench.followed.choice == 0 && bench.followed.subject == nil)
        bench.followed.restore(.car("Red"))
        #expect(bench.car == "Rosso")
        // Opened again in the same launch, it is not put back to what was stored.
        _ = try bench.rename("Rosso", to: "Rouge")
        bench.followed.restore(.car("Red"))
        #expect(bench.car == "Rouge")
        // One chosen before it was restored is by the names there are.
        var chosen = FollowedSubject()
        chosen.follow(Garage.Renaming("Red", to: "Rosso", madeOne: false))
        chosen.choose(.car("Red"))
        chosen.restore(.car("Blue"))
        #expect(chosen.subject == .car("Red"))
    }

    @Test func theCarASessionNamesIsKeptWhileItsLevelIsThere() {
        let id = UUID()
        func place(_ scope: AttributeMappingScope, _ subject: AttributeSubject?, car: String?) -> AttributeWindowPlace {
            AttributeWindowPlace(
                subject: subject, scope: scope, carOfSession: { _ in car },
                isKnownCar: { ["Red", "Blue"].contains($0) }, video: nil)
        }
        var followed = FollowedSubject()
        followed.choose(.session(id, car: "Red"))
        // At the car's level the window has to say which car it was.
        followed.keep(place(.car, followed.subject, car: "Blue"))
        #expect(followed.subject == .session(id, car: "Red"))
        followed.keep(place(.session, followed.subject, car: "Blue"))
        #expect(followed.subject == .session(id, car: "Blue"))
        followed.keep(place(.session, followed.subject, car: nil))
        #expect(followed.subject == .session(id, car: "Blue"))
    }

    @Test func aNewSpellingIsNotTwoCarsMadeOne() throws {
        let bench = try Bench("Red", "Blue")
        defer { bench.close() }
        #expect(try bench.rename("Red", to: "RED").renaming?.madeOne == false)
        #expect(try bench.rename("RED", to: "blue").renaming == Garage.Renaming("RED", to: "Blue", madeOne: true))
        #expect(try bench.rename("Blue", to: " Blue ").renaming == nil)
    }
}
