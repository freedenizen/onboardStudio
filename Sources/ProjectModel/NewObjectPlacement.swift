import Foundation

// MARK: - Where a new object goes (#759)

extension Project {
    /// The space kept between a new object and its neighbours, as a fraction of the frame.
    public static let placementGap = 0.02

    /// Where an object of `frame`'s size goes so that it overlaps no object already on the frame
    /// and keeps `placementGap` from each: `frame` itself when that is free, else the nearest of a
    /// few candidates — just below, above, right or left of each object in the way, and steps of
    /// its own size from `frame` — that is inside the frame and free. Below comes before above,
    /// and right before left, when they are as near. `nil` when none is free, and for a frame
    /// that is not inside the picture to begin with (the whole-frame video, the wheel that rises
    /// out of the bottom edge), whose place is the point of it.
    ///
    /// Videos are not in the way: everything is drawn over them. Nor is an object that covers
    /// almost the whole frame, such as a backdrop, or nothing would ever be free.
    public func freePlace(for frame: UnitRect) -> UnitRect? {
        let epsilon = 1e-9
        func isInside(_ r: UnitRect) -> Bool {
            r.x >= -epsilon && r.y >= -epsilon && r.x + r.width <= 1 + epsilon && r.y + r.height <= 1 + epsilon
        }
        guard isInside(frame) else { return nil }
        let gap = Self.placementGap
        let obstacles = displayObjects.compactMap { object -> UnitRect? in
            if case .video = object.kind { return nil }
            return object.frame.width * object.frame.height >= 0.9 ? nil : object.frame
        }
        func isFree(_ r: UnitRect) -> Bool {
            // Closer than the gap counts as touching; exactly the gap apart is free.
            let margin = gap - epsilon
            return !obstacles.contains { other in
                r.x - margin < other.x + other.width && other.x < r.x + r.width + margin
                    && r.y - margin < other.y + other.height && other.y < r.y + r.height + margin
            }
        }
        if isFree(frame) { return frame }

        let (w, h) = (frame.width, frame.height)
        var candidates: [UnitRect] = []
        for other in obstacles {
            candidates.append(UnitRect(x: frame.x, y: other.y + other.height + gap, width: w, height: h))
            candidates.append(UnitRect(x: frame.x, y: other.y - gap - h, width: w, height: h))
            candidates.append(UnitRect(x: other.x + other.width + gap, y: frame.y, width: w, height: h))
            candidates.append(UnitRect(x: other.x - gap - w, y: frame.y, width: w, height: h))
        }
        for step in 1...6 {
            let k = Double(step)
            for sign in [1.0, -1.0] {
                candidates.append(UnitRect(x: frame.x, y: frame.y + sign * k * (h + gap), width: w, height: h))
                candidates.append(UnitRect(x: frame.x + sign * k * (w + gap), y: frame.y, width: w, height: h))
            }
        }
        func rank(_ r: UnitRect) -> Double {
            let dx = r.x - frame.x
            let dy = r.y - frame.y
            // The distance in millionths, so that two places as near as each other tie, and then
            // below before above and right before left.
            let distance = ((dx * dx + dy * dy).squareRoot() * 1e6).rounded()
            return distance * 4 + (dy >= 0 ? 0 : 2) + (dx >= 0 ? 0 : 1)
        }
        return candidates.filter { isInside($0) && isFree($0) }.min { rank($0) < rank($1) }
    }
}

// MARK: - What an undo step calls the objects it changed (#759)

extension Project {
    /// The objects of `ids` as an undo step names them: one by its label ("RPM", so that the Edit
    /// menu reads *Undo Delete RPM*), its kind when it has no label, and several by their count
    /// ("3 Objects").
    public func undoName(forObjects ids: Set<DisplayObjectID>) -> String {
        let objects = displayObjects.filter { ids.contains($0.id) }
        guard objects.count == 1, let object = objects.first else {
            return "\(Swift.max(objects.count, ids.count)) Objects"
        }
        let label = object.label.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? object.kind.typeName : label
    }
}

extension DisplayObject {
    /// A new object of `kind` for `project`, placed where it covers nothing already on the frame
    /// (#759): its usual place when that is free, else the nearest free place beside what is in
    /// the way. When nowhere is free it takes its usual place, stepped by the count of objects as
    /// it always was, so a second one is not hidden exactly behind the first.
    public static func makeDefault(kind: DisplayObjectKind, inputID: InputID?, placedIn project: Project)
        -> DisplayObject
    {
        var object = makeDefault(kind: kind, inputID: inputID, index: 0)
        let stepped = makeDefault(kind: kind, inputID: inputID, index: project.displayObjects.count).frame
        object.frame = project.freePlace(for: object.frame) ?? stepped
        return object
    }
}
