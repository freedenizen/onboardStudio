/// Which unit a speed-like value is shown in.
public enum SpeedDisplayUnit: String, Codable, Sendable, CaseIterable {
    case mph
    case kph
    case metersPerSecond = "m/s"

    /// Multiplier from the canonical m/s.
    public var factorFromMetersPerSecond: Double {
        switch self {
        case .mph: 2.236_936_29
        case .kph: 3.6
        case .metersPerSecond: 1
        }
    }
}

public struct VideoObjectParams: Hashable, Codable, Sendable {
    public var mirror: Mirror
    public var channelMask: RGBMask

    public init(mirror: Mirror = .none, channelMask: RGBMask = .all) {
        self.mirror = mirror
        self.channelMask = channelMask
    }

    private enum CodingKeys: String, CodingKey {
        case mirror, channelMask
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mirror = try c.decodeIfPresent(Mirror.self, forKey: .mirror) ?? .none
        channelMask = try c.decodeIfPresent(RGBMask.self, forKey: .channelMask) ?? .all
    }
}

public enum ShapeKind: String, Codable, Sendable, CaseIterable {
    case rectangle
    case roundedRectangle
    case ellipse
}

public struct ShapeParams: Hashable, Codable, Sendable {
    public var shape: ShapeKind
    /// The fill, or the start of the gradient (top or left) when `gradientEndColor` is set.
    public var fillColor: RGBAColor
    /// The colour at the bottom (or right) edge; `nil` = a plain fill. A clear start fading to a
    /// dark end makes the band track-day apps put behind their gauges.
    public var gradientEndColor: RGBAColor?
    /// Left to right instead of top to bottom.
    public var gradientHorizontal: Bool
    public var strokeColor: RGBAColor
    /// Stroke width as a fraction of the output height (0 = none).
    public var strokeWidth: Double
    /// Corner radius as a fraction of the shorter object side (rounded rectangles only).
    public var cornerRadius: Double

    public init(
        shape: ShapeKind = .roundedRectangle,
        fillColor: RGBAColor = .translucentBlack,
        strokeColor: RGBAColor = .white,
        strokeWidth: Double = 0,
        cornerRadius: Double = 0.15,
        gradientEndColor: RGBAColor? = nil,
        gradientHorizontal: Bool = false
    ) {
        self.shape = shape
        self.fillColor = fillColor
        self.gradientEndColor = gradientEndColor
        self.gradientHorizontal = gradientHorizontal
        self.strokeColor = strokeColor
        self.strokeWidth = strokeWidth
        self.cornerRadius = cornerRadius
    }

    private enum CodingKeys: String, CodingKey {
        case shape, fillColor, strokeColor, strokeWidth, cornerRadius, gradientEndColor, gradientHorizontal
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ShapeParams()
        shape = try c.decodeIfPresent(ShapeKind.self, forKey: .shape) ?? d.shape
        fillColor = try c.decodeIfPresent(RGBAColor.self, forKey: .fillColor) ?? d.fillColor
        strokeColor = try c.decodeIfPresent(RGBAColor.self, forKey: .strokeColor) ?? d.strokeColor
        strokeWidth = try c.decodeIfPresent(Double.self, forKey: .strokeWidth) ?? d.strokeWidth
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? d.cornerRadius
        gradientEndColor = try c.decodeIfPresent(RGBAColor.self, forKey: .gradientEndColor)
        gradientHorizontal = try c.decodeIfPresent(Bool.self, forKey: .gradientHorizontal) ?? false
    }
}

public struct TextParams: Hashable, Codable, Sendable {
    public var text: String
    /// Font size as a fraction of the object's height (0…1).
    public var fontScale: Double
    public var fontName: String
    public var bold: Bool
    public var color: RGBAColor
    public var backgroundColor: RGBAColor
    public var alignment: TextAlignment
    /// Outline width as a fraction of the font size (0 = none).
    public var outlineWidth: Double
    public var outlineColor: RGBAColor

    public init(
        text: String = "Title",
        fontScale: Double = 0.6,
        fontName: String = "Helvetica Neue",
        bold: Bool = true,
        color: RGBAColor = .white,
        backgroundColor: RGBAColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0),
        alignment: TextAlignment = .center,
        outlineWidth: Double = 0,
        outlineColor: RGBAColor = .black
    ) {
        self.text = text
        self.fontScale = fontScale
        self.fontName = fontName
        self.bold = bold
        self.color = color
        self.backgroundColor = backgroundColor
        self.alignment = alignment
        self.outlineWidth = outlineWidth
        self.outlineColor = outlineColor
    }
}

/// An embedded still image whose rotation, opacity and visibility can follow data channels.
public struct ImageObjectParams: Hashable, Codable, Sendable {
    /// Channel role identifier driving rotation, or `nil` for a static image.
    public var rotationChannel: String?
    /// Degrees of rotation per unit of the channel value (e.g. 1 for a heading channel).
    public var degreesPerUnit: Double
    /// Static rotation in degrees added to any channel-driven rotation.
    public var rotation: Double
    /// Channel whose value (0…1 after scaling) drives opacity, or `nil`.
    public var opacityChannel: String?
    public var opacityScale: Double
    /// Channel that makes the image flash when above `flashThreshold`, or `nil`.
    public var flashChannel: String?
    public var flashThreshold: Double
    public var flashHertz: Double
    public var keepAspect: Bool

    public init(
        rotationChannel: String? = nil,
        degreesPerUnit: Double = 1,
        rotation: Double = 0,
        opacityChannel: String? = nil,
        opacityScale: Double = 1,
        flashChannel: String? = nil,
        flashThreshold: Double = 0,
        flashHertz: Double = 3,
        keepAspect: Bool = true
    ) {
        self.rotationChannel = rotationChannel
        self.degreesPerUnit = degreesPerUnit
        self.rotation = rotation
        self.opacityChannel = opacityChannel
        self.opacityScale = opacityScale
        self.flashChannel = flashChannel
        self.flashThreshold = flashThreshold
        self.flashHertz = flashHertz
        self.keepAspect = keepAspect
    }
}

/// The type-specific part of a display object.
public enum DisplayObjectKind: Hashable, Codable, Sendable {
    case video(VideoObjectParams)
    case speedometer(GaugeParams)
    case tachometer(GaugeParams)
    case gauge(GaugeParams)
    case trackMap(TrackMapParams)
    case gForce(GForceParams)
    case timer(TimerParams)
    case textData(TextDataParams)
    case shape(ShapeParams)
    case text(TextParams)
    case image(ImageObjectParams)
    case bar(BarParams)
    case graph(GraphParams)
    case gear(GearParams)
    case lapCounter(LapCounterParams)
    case scripted(ScriptedParams)
    case indicator(IndicatorParams)
    case lapPanel(LapPanelParams)
    case statCard(StatCardParams)
    case sectorPanel(SectorPanelParams)
    case steeringWheel(SteeringWheelParams)
    case cornerCallout(CornerCalloutParams)

    public var typeName: String {
        switch self {
        case .video: "Video"
        case .speedometer: "Speedometer"
        case .tachometer: "Tachometer"
        case .gauge: "Gauge"
        case .trackMap: "Track Map"
        case .gForce: "G-Force"
        case .timer: "Timer"
        case .textData: "Text Data"
        case .shape: "Shape"
        case .text: "Text"
        case .image: "Image"
        case .bar: "Bar"
        case .graph: "Graph"
        case .gear: "Gear"
        case .lapCounter: "Lap Counter"
        case .scripted: "Script"
        case .indicator: "Indicator"
        case .lapPanel: "Timing Panel"
        case .statCard: "Stat Card"
        case .sectorPanel: "Sector Times"
        case .cornerCallout: "Corner Callout"
        case .steeringWheel: "Steering Wheel"
        }
    }

    /// Objects fed by a telemetry input.
    public var needsData: Bool {
        switch self {
        case .video, .shape, .text, .image: false
        default: true
        }
    }

    /// The gauge parameters for the three round-gauge kinds.
    public var gaugeParams: GaugeParams? {
        switch self {
        case .speedometer(let p), .tachometer(let p), .gauge(let p): p
        default: nil
        }
    }

    /// The same kind with `params` in place of its own; a kind that is no round gauge unchanged.
    public func replacingGaugeParams(_ params: GaugeParams) -> DisplayObjectKind {
        switch self {
        case .speedometer: .speedometer(params)
        case .tachometer: .tachometer(params)
        case .gauge: .gauge(params)
        default: self
        }
    }

    /// What this object's own speed-unit setting says, or `automatic` for a kind that has none
    /// to say it with. The five kinds that draw a speed are the five that carry the setting.
    public var speedUnit: SpeedUnitSetting {
        switch self {
        case .speedometer(let p), .tachometer(let p), .gauge(let p): p.speedUnit
        case .bar(let p): p.speedUnit
        case .graph(let p): p.speedUnit
        case .textData(let p): p.speedUnit
        case .lapPanel(let p): p.speedUnit
        case .statCard(let p): p.speedUnit
        default: .automatic
        }
    }

    /// The channels this object draws a *value* of, and so the ones an object-level display unit
    /// applies to. A light and a steering wheel read a channel too, but they draw a lamp and an
    /// angle rather than a number in a unit, so neither has a unit to choose.
    public var displayChannels: [String] {
        switch self {
        case .speedometer(let p), .tachometer(let p), .gauge(let p): [p.channel]
        case .bar(let p): [p.channel]
        case .textData(let p): [p.channel]
        case .graph(let p): p.series.map(\.channel) + (p.axis == .channel ? [p.xChannel] : [])
        // The timing panel has no channel to name: it always draws speed and the delta from it.
        case .lapPanel: ["speed", "speedDelta"]
        // The card's only number in a unit is its top speed.
        case .statCard: ["speed"]
        default: []
        }
    }

    /// Objects that draw text, and so the ones a font can be chosen for (#118). A script chooses
    /// its own fonts in its code, so it is not one of them.
    public var drawsText: Bool {
        switch self {
        case .video, .shape, .image, .scripted, .steeringWheel: false
        default: true
        }
    }

    /// Objects whose params already size their text, so a second size control would compete with
    /// the first.
    public var sizesOwnText: Bool {
        switch self {
        case .text, .textData, .gear: true
        default: false
        }
    }

    /// Every channel this object names, as `name` says it is called now (#921).
    mutating func renameChannels(_ name: (String) -> String) {
        switch self {
        case .speedometer(var params), .tachometer(var params), .gauge(var params):
            params.channel = name(params.channel)
            params.secondChannel = name(params.secondChannel)
            self = replacingGaugeParams(params)
        case .bar(var params):
            params.channel = name(params.channel)
            self = .bar(params)
        case .textData(var params):
            params.channel = name(params.channel)
            self = .textData(params)
        case .gear(var params):
            params.channel = name(params.channel)
            self = .gear(params)
        case .indicator(var params):
            params.channel = name(params.channel)
            self = .indicator(params)
        case .steeringWheel(var params):
            params.channel = name(params.channel)
            self = .steeringWheel(params)
        case .graph(var params):
            for index in params.series.indices { params.series[index].channel = name(params.series[index].channel) }
            params.xChannel = name(params.xChannel)
            self = .graph(params)
        case .gForce(var params):
            params.lateralChannel = name(params.lateralChannel)
            params.longitudinalChannel = name(params.longitudinalChannel)
            self = .gForce(params)
        case .trackMap(var params):
            params.colorChannel = params.colorChannel.map(name)
            self = .trackMap(params)
        case .image(var params):
            params.rotationChannel = params.rotationChannel.map(name)
            params.opacityChannel = params.opacityChannel.map(name)
            params.flashChannel = params.flashChannel.map(name)
            self = .image(params)
        default:
            break
        }
    }

    /// A graph as graphs drew before #156, with the current moment at the right edge; anything
    /// else unchanged. For the migrations of files saved before then.
    mutating func pinGraphPlayheadToTheRightEdge() {
        guard case .graph(var params) = self else { return }
        params.pinPlayheadToTheRightEdge()
        self = .graph(params)
    }

    /// A track map as maps drew before #819, each corner's number centred on its apex; anything
    /// else unchanged. For the migrations of files saved before then.
    mutating func pinCornerLabelsOnApex() {
        guard case .trackMap(var params) = self else { return }
        params.legacyCornerLabelsOnApex = true
        self = .trackMap(params)
    }

    /// A track map as maps drew before #862, each corner's number placed in turn order even where
    /// that put it across another stretch of the line; anything else unchanged. For the migrations
    /// of files saved before then.
    mutating func pinCornerLabelsInTurnOrder() {
        guard case .trackMap(var params) = self else { return }
        params.legacyCornerLabelsInTurnOrder = true
        self = .trackMap(params)
    }

    /// A track map as maps drew before #918, a line and no road; anything else unchanged. For the
    /// migrations of files saved before then.
    mutating func pinTrackMapWithoutRoad() {
        guard case .trackMap(var params) = self else { return }
        params.showRoad = false
        self = .trackMap(params)
    }

    /// A timer as timers drew before #792, its Best mode showing the best lap so far; anything
    /// else unchanged. For the migrations of files saved before then.
    mutating func pinTimerBestToSoFar() {
        guard case .timer(var params) = self else { return }
        params.bestLap = .soFar
        self = .timer(params)
    }

    /// Objects fed by an image input.
    public var needsImage: Bool {
        if case .image = self { return true }
        return false
    }

    /// Objects drawn by the overlay renderer (everything except video layers).
    public var isOverlay: Bool {
        if case .video = self { return false }
        return true
    }
}

/// Something drawn on the output frame: a video layer or a data visualisation.
public struct DisplayObject: Identifiable, Hashable, Codable, Sendable {
    public var id: DisplayObjectID
    public var label: String
    /// The input feeding this object (a video for `.video`, a data file for everything else).
    public var inputID: InputID?
    public var frame: UnitRect
    public var opacity: Double
    public var isVisible: Bool
    public var kind: DisplayObjectKind
    /// The unit this object draws its channel in, whatever the levels above it chose (#89).
    /// `nil` follows the attribute's display unit, and through it the unit the data is read in.
    ///
    /// One field on the object rather than one per params struct, because it says something about
    /// how the object presents its channel rather than about what kind of object it is — and
    /// because a temperature gauge wants it just as much as a speedometer does. Speed keeps its
    /// own `speedUnit` on the params: #75 shipped that, projects are saved with it, and it spells
    /// km/h `kph` where this would spell it `km/h`.
    ///
    /// Text, for the same reason `AttributeMapping`'s units are: `ProjectModel` holds the document
    /// schema and does not depend on `TelemetryKit`.
    public var displayUnit: String?
    /// The font every piece of this object's text is drawn in (#118). `nil` follows the project's
    /// font, and without one the object's built-in fonts — so a project saved before fonts could
    /// be chosen draws exactly as it did.
    public var typeface: Typeface?
    /// This object's text drawn larger or smaller than it lays it out, as a multiple (#118):
    /// `nil` is 1. Objects whose params already size their text (Text, Text Data, Gear) keep
    /// their own size controls; this scales on top of them.
    public var textScale: Double?
    /// A finished object the mouse leaves alone (#90): the preview does not pick it up and the
    /// arrow keys do not nudge it, but it still draws and still edits in the inspector.
    public var isLocked: Bool
    /// The group it moves, resizes and nudges with, or `nil` on its own (#90).
    public var groupID: ObjectGroupID?
    /// Shows the compared lap of the project's lap comparison rather than the lap playing (#154):
    /// a video object draws the compared lap's picture, kept level by distance; a data object
    /// reads the compared lap's data at the same point round the lap. Ignored when the project is
    /// not comparing laps.
    public var followsComparedLap: Bool

    public init(
        id: DisplayObjectID = DisplayObjectID(),
        label: String,
        inputID: InputID?,
        frame: UnitRect,
        opacity: Double = 1,
        isVisible: Bool = true,
        kind: DisplayObjectKind,
        displayUnit: String? = nil,
        typeface: Typeface? = nil,
        textScale: Double? = nil,
        isLocked: Bool = false,
        groupID: ObjectGroupID? = nil,
        followsComparedLap: Bool = false
    ) {
        self.id = id
        self.label = label
        self.inputID = inputID
        self.frame = frame
        self.opacity = opacity
        self.isVisible = isVisible
        self.kind = kind
        self.displayUnit = displayUnit
        self.typeface = typeface
        self.textScale = textScale
        self.isLocked = isLocked
        self.groupID = groupID
        self.followsComparedLap = followsComparedLap
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, inputID, frame, opacity, isVisible, kind, displayUnit, typeface, textScale, isLocked, groupID
        case followsComparedLap
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(DisplayObjectID.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        inputID = try c.decodeIfPresent(InputID.self, forKey: .inputID)
        frame = try c.decode(UnitRect.self, forKey: .frame)
        opacity = try c.decode(Double.self, forKey: .opacity)
        isVisible = try c.decode(Bool.self, forKey: .isVisible)
        kind = try c.decode(DisplayObjectKind.self, forKey: .kind)
        displayUnit = try c.decodeIfPresent(String.self, forKey: .displayUnit)
        typeface = try c.decodeIfPresent(Typeface.self, forKey: .typeface)
        textScale = try c.decodeIfPresent(Double.self, forKey: .textScale)
        // Absent before objects could be locked or grouped, which is what every such object was.
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        groupID = try c.decodeIfPresent(ObjectGroupID.self, forKey: .groupID)
        // Absent before laps could be compared, when every object showed the lap playing.
        followsComparedLap = try c.decodeIfPresent(Bool.self, forKey: .followsComparedLap) ?? false
    }
}
