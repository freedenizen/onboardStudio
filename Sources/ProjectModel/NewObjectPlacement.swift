import Foundation

// MARK: - Where a new object goes (#759)

extension Project {
    /// The space kept between a new object and its neighbours, as a fraction of the frame.
    public static let placementGap = 0.02

    /// The margin a standard place keeps from the frame's edges, as the built-in templates do.
    public static let placementMargin = 0.03

    /// Where an object of `frame`'s size goes so that it overlaps no object already on the frame
    /// and keeps `placementGap` from each, trying in turn:
    ///
    /// 1. `frame` itself, the kind's usual place, when that is free;
    /// 2. beside an object of the same `kind` — a Brake Bar under the Throttle Bar — the nearest;
    /// 3. a nudge from `frame` of no more than its own size, beside what is in the way;
    /// 4. the standard places along the frame's edges (`standardPlaces(for:)`), the first free;
    /// 5. the nearest free place beside an object in the way, or in steps of its own size.
    ///
    /// Without the fourth, a Brake Bar added to the Classic Dash took the nearest free place to its
    /// usual one, five bars' height away and perched on top of the tachometer, across the middle
    /// of the picture (#870). `nil` when nowhere is free, and for a frame that is not inside the picture to begin
    /// with (the whole-frame video, the wheel that rises out of the bottom edge), whose place is
    /// the point of it.
    ///
    /// Videos are not in the way: everything is drawn over them. Nor is an object that covers
    /// almost the whole frame, such as a backdrop, or nothing would ever be free.
    public func freePlace(for frame: UnitRect, kind: DisplayObjectKind? = nil) -> UnitRect? {
        let epsilon = 1e-9
        func isInside(_ r: UnitRect) -> Bool {
            r.x >= -epsilon && r.y >= -epsilon && r.x + r.width <= 1 + epsilon && r.y + r.height <= 1 + epsilon
        }
        guard isInside(frame) else { return nil }
        let gap = Self.placementGap
        let obstacles = displayObjects.compactMap { object -> (frame: UnitRect, kind: String)? in
            if case .video = object.kind { return nil }
            return object.frame.width * object.frame.height >= 0.9 ? nil : (object.frame, object.kind.typeName)
        }
        func isFree(_ r: UnitRect) -> Bool {
            // Closer than the gap counts as touching; exactly the gap apart is free.
            let margin = gap - epsilon
            return !obstacles.contains { other in
                let other = other.frame
                return r.x - margin < other.x + other.width && other.x < r.x + r.width + margin
                    && r.y - margin < other.y + other.height && other.y < r.y + r.height + margin
            }
        }
        if isFree(frame) { return frame }

        let (w, h) = (frame.width, frame.height)
        func beside(_ other: UnitRect) -> [UnitRect] {
            [
                UnitRect(x: frame.x, y: other.y + other.height + gap, width: w, height: h),
                UnitRect(x: frame.x, y: other.y - gap - h, width: w, height: h),
                UnitRect(x: other.x + other.width + gap, y: frame.y, width: w, height: h),
                UnitRect(x: other.x - gap - w, y: frame.y, width: w, height: h),
                // In line with it, for one of its own kind: under it, over it, after it.
                UnitRect(x: other.x, y: other.y + other.height + gap, width: w, height: h),
                UnitRect(x: other.x, y: other.y - gap - h, width: w, height: h),
                UnitRect(x: other.x + other.width + gap, y: other.y, width: w, height: h),
            ]
        }
        func rank(_ r: UnitRect) -> Double {
            let dx = r.x - frame.x
            let dy = r.y - frame.y
            // The distance in millionths, so that two places as near as each other tie, and then
            // below before above and right before left.
            let distance = ((dx * dx + dy * dy).squareRoot() * 1e6).rounded()
            return distance * 4 + (dy >= 0 ? 0 : 2) + (dx >= 0 ? 0 : 1)
        }
        func nearest(_ candidates: [UnitRect]) -> UnitRect? {
            candidates.filter { isInside($0) && isFree($0) }.min { rank($0) < rank($1) }
        }

        if let kind {
            let own = obstacles.filter { $0.kind == kind.typeName }.flatMap { beside($0.frame).suffix(3) }
            if let place = nearest(own) { return place }
        }
        var candidates = obstacles.flatMap { beside($0.frame).prefix(4) }
        for step in 1...6 {
            let k = Double(step)
            for sign in [1.0, -1.0] {
                candidates.append(UnitRect(x: frame.x, y: frame.y + sign * k * (h + gap), width: w, height: h))
                candidates.append(UnitRect(x: frame.x + sign * k * (w + gap), y: frame.y, width: w, height: h))
            }
        }
        // A nudge of no more than its own size keeps it where it was meant to be.
        let reach = candidates.filter {
            abs($0.x - frame.x) <= w + gap + epsilon && abs($0.y - frame.y) <= h + gap + epsilon
        }
        if let place = nearest(reach) { return place }
        if let place = Self.standardPlaces(for: frame).first(where: { isInside($0) && isFree($0) }) { return place }
        return nearest(candidates)
    }

    /// The places a new object of `frame`'s size is tried in, in turn, when its usual place is
    /// taken: along the foot of the frame, then its head, then its sides, each `placementMargin`
    /// from the edges — where overlays stand, out of the middle of the picture.
    public static func standardPlaces(for frame: UnitRect) -> [UnitRect] {
        let (w, h, m) = (frame.width, frame.height, placementMargin)
        let (left, centre, right) = (m, (1 - w) / 2, 1 - m - w)
        let (top, middle, bottom) = (m, (1 - h) / 2, 1 - m - h)
        return [
            (centre, bottom), (left, bottom), (right, bottom),
            (centre, top), (left, top), (right, top),
            (left, middle), (right, middle),
        ].map { UnitRect(x: $0.0, y: $0.1, width: w, height: h) }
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
    /// (#759): its usual place when that is free, else beside one of its own kind, else a
    /// standard place along the frame's edges, else the nearest free place beside what is in the
    /// way (#870, `Project.freePlace(for:kind:)`). When nowhere is free it takes its usual place,
    /// stepped by the count of objects as it always was, so a second one is not hidden exactly
    /// behind the first.
    public static func makeDefault(kind: DisplayObjectKind, inputID: InputID?, placedIn project: Project)
        -> DisplayObject
    {
        var object = makeDefault(kind: kind, inputID: inputID, index: 0)
        let stepped = makeDefault(kind: kind, inputID: inputID, index: project.displayObjects.count).frame
        object.frame = project.freePlace(for: object.frame, kind: kind) ?? stepped
        return object
    }
}
