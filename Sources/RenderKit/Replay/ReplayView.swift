import SceneKit
import simd

/// What the replay's camera shows at a moment: where it stands, which way it looks, and through what lens.
///
/// The look is kept as a heading and as how far along the ground and how far down the target is, so two
/// views can be mixed without the picture ever rolling or turning over: the horizon stays level, and the
/// tilt is always between the tilts of the two, whichever way they face (#925).
struct ReplayView: Equatable {
    var position: SIMD3<Float>
    /// Radians about the vertical, anticlockwise from above; 0 looks north.
    var heading: Float
    /// How far away along the ground the target is, and how far below the camera.
    var reach: Float
    var drop: Float
    /// Degrees from the bottom of the picture to its top, in perspective.
    var fieldOfView: Float = 60
    /// Half the height of ground in the picture of an orthographic lens; `nil` in perspective.
    var scale: Float?
    var haze = Haze()
    /// How much further back the camera stands than the orthographic one it stands in for.
    var standBack: Float = 0

    /// How far away the sky's colour begins, how far away there is nothing else, and how far is drawn.
    struct Haze: Equatable {
        var start: Float = 800
        var end: Float = 4_000
        var limit: Float = 6_000
    }

    init(from position: SIMD3<Float>, to target: SIMD3<Float>) {
        self.position = position
        let look = target - position
        reach = simd_length(SIMD2(look.x, look.z))
        drop = -look.y
        // Straight down faces no way at all: north, then, which is up in the view from above.
        heading = reach > 0 ? atan2(-look.x, -look.z) : 0
    }

    /// How far away the target is.
    var distance: Float { simd_length(SIMD2(reach, drop)) }

    var orientation: simd_quatf {
        simd_quatf(angle: heading, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -atan2(drop, reach), axis: SIMD3(1, 0, 0))
    }

    var forward: SIMD3<Float> { orientation.act(SIMD3(0, 0, -1)) }

    /// What a car's label is sized from: the camera, or the orthographic one it stands in for.
    var labelEye: SIMD3<Float> { position + forward * standBack }

    /// The same view in perspective: from the height at which the same ground fills the picture, so a lens
    /// that changes from one to the other changes nothing but how lines converge. A perspective view is
    /// that already.
    var inPerspective: ReplayView {
        guard let scale, distance > 0 else { return self }
        var view = self
        let far = scale / tan(fieldOfView * .pi / 360)
        let near = distance
        view.scale = nil
        view.position = position - forward * (far - near)
        view.reach = reach * far / near
        view.drop = drop * far / near
        view.standBack = far - near
        // The haze goes by the distance from the camera, which the whole circuit now is further from, and
        // more evenly. Put it where the middle and the sides of the picture have what they had.
        let side = scale * 1.5
        func away(_ height: Float) -> Float { simd_length(SIMD2(height, side)) - height }
        let ratio = away(near) / away(far)
        view.haze.start = far + (haze.start - near) / ratio
        view.haze.end = far + (haze.end - near) / ratio
        view.haze.limit = haze.limit + far - near
        return view
    }

    /// `amount` of the way from this view to `other`, turning by `turn` in all. Both are in perspective or
    /// neither is.
    func mixed(with other: ReplayView, turn: Float, amount: Float) -> ReplayView {
        func mix(_ from: Float, _ to: Float) -> Float { from + (to - from) * amount }
        var view = self
        view.position = position + (other.position - position) * amount
        view.heading = heading + turn * amount
        view.reach = mix(reach, other.reach)
        view.drop = mix(drop, other.drop)
        view.fieldOfView = mix(fieldOfView, other.fieldOfView)
        if let scale, let wanted = other.scale { view.scale = mix(scale, wanted) }
        view.haze.start = mix(haze.start, other.haze.start)
        view.haze.end = mix(haze.end, other.haze.end)
        view.haze.limit = mix(haze.limit, other.haze.limit)
        view.standBack = mix(standBack, other.standBack)
        return view
    }

    /// Raised to `height` if it is lower, still looking at its target.
    mutating func raise(to height: Float) {
        guard position.y < height else { return }
        drop += height - position.y
        position.y = height
    }
}

/// A change from one view to another over 0.6 s, slow at both ends.
struct ReplayViewChange {
    private let from: ReplayView
    private var elapsed: Float = 0
    private var turn: Float?

    init(from: ReplayView) { self.from = from }

    /// `step` seconds further on, on the way to `goal`, which may be moving; `nil` once it has arrived.
    /// Between an orthographic view and a perspective one, all of the way is in perspective.
    mutating func advance(by step: Float, to goal: ReplayView) -> ReplayView? {
        elapsed = min(1, elapsed + step / 0.6)
        guard elapsed < 1 else { return nil }
        let flat = from.scale != nil && goal.scale != nil
        let (from, goal) = flat ? (self.from, goal) : (self.from.inPerspective, goal.inPerspective)
        // The short way round to begin with, and the same way from then on: a car that turns while the
        // camera is on its way must not send it round the other side.
        let before = turn ?? 0
        let now = before + remainder(goal.heading - from.heading - before, 2 * .pi)
        turn = now
        return from.mixed(with: goal, turn: now, amount: elapsed * elapsed * (3 - 2 * elapsed))
    }
}
