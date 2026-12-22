extension Project {
    /// The track maps saved with an Apple Maps picture behind them, which new ones are not offered (#919).
    public var trackMapsWithPicture: [DisplayObject] {
        displayObjects.filter { object in
            guard case .trackMap(let params) = object.kind else { return false }
            return !MapBackgroundStyle.offered.contains(params.background)
        }
    }
}
