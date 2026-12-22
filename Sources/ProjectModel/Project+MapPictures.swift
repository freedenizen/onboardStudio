extension DisplayObjectKind {
    /// The Apple Maps picture behind a track map; `.none` for anything else, where setting it does nothing.
    var mapPicture: MapBackgroundStyle {
        get {
            guard case .trackMap(let params) = self else { return .none }
            return params.background
        }
        set {
            guard case .trackMap(var params) = self else { return }
            params.background = newValue
            self = .trackMap(params)
        }
    }
}

extension Project {
    /// The track maps saved with an Apple Maps picture behind them, which new ones are not offered (#919).
    public var trackMapsWithPicture: [DisplayObject] {
        displayObjects.filter { !MapBackgroundStyle.offered.contains($0.kind.mapPicture) }
    }
}
