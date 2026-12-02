import Foundation
import Testing

@testable import ProjectModel

/// A new object lands where it covers nothing (#759): a Throttle Bar and a Brake Bar added one
/// after the other landed on the tachometer and on each other.
@Suite("Where a new object goes (#759)")
struct NewObjectPlacementTests {
    let gap = Project.placementGap

    func object(_ label: String, _ frame: UnitRect, kind: DisplayObjectKind = .shape(ShapeParams())) -> DisplayObject {
        DisplayObject(label: label, inputID: nil, frame: frame, kind: kind)
    }

    func overlaps(_ a: UnitRect, _ b: UnitRect) -> Bool {
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
    }

    func isInside(_ r: UnitRect) -> Bool {
        r.x >= -1e-9 && r.y >= -1e-9 && r.x + r.width <= 1 + 1e-9 && r.y + r.height <= 1 + 1e-9
    }

    /// The bar as Add Object makes it.
    var bar: DisplayObjectKind { .bar(BarParams(channel: "throttle", label: "THROTTLE")) }

    @Test func aFreeUsualPlaceIsKept() {
        let project = Project(displayObjects: [object("Map", UnitRect(x: 0.03, y: 0.03, width: 0.18, height: 0.3))])
        let usual = DisplayObject.makeDefault(kind: bar, inputID: nil, index: 0).frame
        #expect(DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project).frame == usual)
    }

    @Test func aNewObjectAvoidsOneAlreadyThere() {
        let usual = DisplayObject.makeDefault(kind: bar, inputID: nil, index: 0).frame
        let tacho = object("Tachometer", UnitRect(x: usual.x + 0.1, y: usual.y - 0.1, width: 0.22, height: 0.2))
        let project = Project(displayObjects: [tacho])
        let placed = DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project).frame
        #expect(!overlaps(placed, tacho.frame))
        #expect(isInside(placed))
        #expect(placed.width == usual.width && placed.height == usual.height, "Placing it resized it")
    }

    @Test func twoBarsStackOneUnderTheOtherWithAGap() throws {
        var project = Project(displayObjects: [
            object("Camera", .full, kind: .video(VideoObjectParams())),
            object(
                "Tachometer", UnitRect(x: 0.72, y: 0.58, width: 0.22, height: 0.38), kind: .tachometer(.tachometer())),
        ])
        let throttle = DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project)
        project.displayObjects.append(throttle)
        let brake = DisplayObject.makeDefault(
            kind: .bar(BarParams(channel: "brake", label: "BRAKE")), inputID: nil, placedIn: project)
        #expect(!overlaps(throttle.frame, brake.frame))
        #expect(!overlaps(brake.frame, project.displayObjects[1].frame), "The brake bar is on the tachometer")
        #expect(!overlaps(throttle.frame, project.displayObjects[1].frame), "The throttle bar is on the tachometer")
        // One under the other, in line, a gap between them.
        #expect(abs(brake.frame.x - throttle.frame.x) < 1e-9)
        #expect(abs(brake.frame.y - (throttle.frame.y + throttle.frame.height + gap)) < 1e-9)
        #expect(isInside(brake.frame))
    }

    /// A video is drawn under everything, and the whole frame is its place: it is not in the way.
    @Test func aVideoIsNotInTheWay() {
        let project = Project(displayObjects: [object("Camera", .full, kind: .video(VideoObjectParams()))])
        let usual = DisplayObject.makeDefault(kind: bar, inputID: nil, index: 0).frame
        #expect(DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project).frame == usual)
    }

    @Test func aFullFrameFallsBackToTheUsualPlace() {
        // Four quarters cover every place there is.
        let quarters = [(0.0, 0.0), (0.5, 0.0), (0.0, 0.5), (0.5, 0.5)].map { x, y in
            object("Q", UnitRect(x: x, y: y, width: 0.5, height: 0.5))
        }
        let project = Project(displayObjects: quarters)
        let stepped = DisplayObject.makeDefault(kind: bar, inputID: nil, index: quarters.count).frame
        #expect(project.freePlace(for: DisplayObject.makeDefault(kind: bar, inputID: nil, index: 0).frame) == nil)
        #expect(DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project).frame == stepped)
    }

    /// Whatever is already there, every kind lands inside the frame — but for the wheel, whose
    /// upper arc rising out of the bottom edge is the point of it, and the whole-frame video.
    @Test func everyKindLandsInsideTheFrame() {
        var project = Project()
        for template in DisplayObject.templates {
            let placed = DisplayObject.makeDefault(kind: template.kind, inputID: nil, placedIn: project)
            if case .steeringWheel = template.kind {
                #expect(placed.frame == DisplayObject.makeDefault(kind: template.kind, inputID: nil, index: 0).frame)
            } else {
                #expect(isInside(placed.frame), "\(template.name) was placed off the frame: \(placed.frame)")
            }
            project.displayObjects.append(placed)
        }
    }

    /// Each new object of a crowded project still avoids every one before it while there is room.
    @Test func severalNewObjectsDoNotOverlap() {
        var project = Project()
        for _ in 0..<4 {
            let placed = DisplayObject.makeDefault(kind: bar, inputID: nil, placedIn: project)
            for other in project.displayObjects {
                #expect(!overlaps(placed.frame, other.frame))
            }
            project.displayObjects.append(placed)
        }
    }
}

@Suite("A new bar's caption is its channel's unit (#759)")
struct NewBarCaptionTests {
    func summary(_ identifier: String, unit: String, _ low: Double, _ high: Double) -> ChannelSummary {
        ChannelSummary(identifier: identifier, name: identifier, unit: unit, minValue: low, maxValue: high)
    }

    @Test func aChannelWithAUnitGivesTheCaptionItsUnit() {
        let brake = BarParams(channel: "brake", label: "BRAKE", unitLabel: "%")
        let fitted = brake.fitted(to: [summary("brake", unit: "bar", 0, 92)])
        #expect(fitted.unitLabel == "bar")
    }

    /// The template's "%" was a guess; a channel with no unit has none to show.
    @Test func aChannelWithoutAUnitShowsNone() {
        let brake = BarParams(channel: "brake", label: "BRAKE", unitLabel: "%")
        #expect(brake.fitted(to: [summary("brake", unit: "", 0, 2400)]).unitLabel.isEmpty)
    }

    /// A percentage is drawn against a percentage's scale: a pedal pressed to 60 % fills 60 % of it.
    @Test func aPercentageGetsTheWholeScale() {
        let brake = BarParams(channel: "brake", label: "BRAKE")
        let fitted = brake.fitted(to: [summary("brake", unit: "%", 0, 61)])
        #expect(fitted.unitLabel == "%")
        #expect(fitted.minValue == 0 && fitted.maxValue == 100)
        // Not one that reads past 100: that is not a percentage of anything.
        #expect(brake.fitted(to: [summary("brake", unit: "%", 0, 140)]).maxValue > 100)
    }

    /// The caption is stored when the bar is made, so a saved bar draws the caption it was saved
    /// with: opening the project changes nothing.
    @Test func aSavedBarKeepsItsCaption() throws {
        let saved = Project(displayObjects: [
            DisplayObject(
                label: "Brake Bar", inputID: nil, frame: UnitRect(x: 0.3, y: 0.8, width: 0.4, height: 0.05),
                kind: .bar(BarParams(channel: "brake", label: "BRAKE", maxValue: 60, unitLabel: "%")))
        ])
        var opened = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(saved))
        try opened.migrateIfNeeded()
        #expect(opened.displayObjects == saved.displayObjects)
    }
}

@Suite("What an undo step calls the objects it changed (#759)")
struct ObjectUndoNameTests {
    func object(_ label: String) -> DisplayObject {
        DisplayObject(label: label, inputID: nil, frame: .full, kind: .shape(ShapeParams()))
    }

    @Test func oneObjectIsNamedByItsLabel() {
        let rpm = object("RPM")
        let project = Project(displayObjects: [rpm, object("Speed")])
        #expect(project.undoName(forObjects: [rpm.id]) == "RPM")
        #expect("Delete \(project.undoName(forObjects: [rpm.id]))" == "Delete RPM")
    }

    @Test func oneWithoutALabelIsNamedByItsKind() {
        let blank = object("  ")
        #expect(Project(displayObjects: [blank]).undoName(forObjects: [blank.id]) == "Shape")
    }

    @Test func severalAreCounted() {
        let objects = [object("A"), object("B"), object("C")]
        let project = Project(displayObjects: objects)
        #expect(project.undoName(forObjects: Set(objects.map(\.id))) == "3 Objects")
    }
}
