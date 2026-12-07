import CoreGraphics
import Foundation
import ProjectModel
import TelemetryKit

/// Turns a project's display objects into overlay drawings and video layers. Pure: media and data
/// loading happen elsewhere and are passed in.
public enum RenderPlanner {
    /// Video layers in draw order, keyed by the composition track ID assigned to each video input.
    /// Input picture settings and object mirror/mask combine into the layer transform.
    public static func videoLayers(
        for project: Project, objects: [DisplayObject]? = nil, trackIDs: [InputID: Int32],
        sourceTransforms: [Int32: CGAffineTransform] = [:], comparedTrackID: Int32? = nil,
        stabilisationPaths: [InputID: StabilisationPath] = [:], lapComparison: LapTimeWarp? = nil
    ) -> [VideoLayer] {
        (objects ?? project.displayObjects).compactMap { object -> VideoLayer? in
            guard object.isVisible, case .video(let params) = object.kind, let inputID = object.inputID else {
                return nil
            }
            // The compared lap's picture is a track of its own, kept level with the lap by distance
            // (#154); without one, it shows nothing rather than the wrong moment.
            let follows = object.followsComparedLap && project.lapComparison != nil
            guard let trackID = follows ? comparedTrackID : trackIDs[inputID] else { return nil }
            var transform = VideoTransform()
            var stabilisation: LayerStabilisation?
            if let input = project.input(inputID), case .video(let settings) = input.kind {
                if settings.stabilisation.isActive, let path = stabilisationPaths[inputID] {
                    stabilisation = LayerStabilisation(
                        path: path, zoom: settings.stabilisation.zoom, sync: input.sync,
                        warp: follows ? lapComparison : nil)
                }
                transform = VideoTransform(
                    lens: settings.lens, crop: project.settings.framing.effectiveCrop(over: settings.crop),
                    rotation: settings.rotation, mirror: settings.mirror,
                    color: settings.color,
                    chromaKey: settings.chromaKey)
            }
            transform.mirror = Mirror(
                horizontal: transform.mirror.horizontal != params.mirror.horizontal,
                vertical: transform.mirror.vertical != params.mirror.vertical)
            transform.channelMask = params.channelMask
            return VideoLayer(
                trackID: trackID, frame: object.frame, opacity: object.opacity, transform: transform,
                sourceTransform: sourceTransforms[trackID] ?? .identity, stabilisation: stabilisation)
        }
    }

    /// Builds the drawing for a scripted object; supplied by the Scripting module so RenderKit
    /// stays free of JavaScriptCore.
    public typealias ScriptRendererFactory = @Sendable (ScriptedParams, ObjectContext) -> any OverlayDrawing

    /// The unit the session's speed was recorded in, which is what *Automatic* resolves to.
    ///
    /// Only the three the app can display; anything else — or no speed channel at all — has no
    /// opinion, and the chain falls through to its last resort.
    ///
    /// Asks the session, not the channel: `SessionBuilder` converts every speed channel to m/s
    /// on import, so the channel's own unit would answer m/s for every file ever loaded.
    public static func recordedSpeedUnit(of session: TelemetrySession) -> SpeedDisplayUnit? {
        switch session.recordedUnit(of: .speed) {
        case .milesPerHour: .mph
        case .kilometersPerHour: .kph
        case .metersPerSecond: .metersPerSecond
        default: nil
        }
    }

    /// The data input an object reads: its own, except that an image object takes its picture
    /// from an image input and its data from the first data input.
    static func dataInputID(for object: DisplayObject, in project: Project) -> InputID? {
        object.kind.needsImage ? project.dataInputs.first?.id : object.inputID
    }

    /// #75's chain for one object — object → project → app → the data it reads — so the
    /// renderer and the inspector describing what the renderer will do agree by construction.
    ///
    /// `regionalSpeedUnit` is the road unit of the user's region, which stands in for a file that
    /// recorded metres per second (#464). Given by the caller, as the app's unit is, so the
    /// planner stays a pure function of what it is given; a project saved before schema 3 does
    /// not take it, and goes on showing what its file recorded.
    public static func unitResolver(
        for object: DisplayObject, in project: Project, sessions: [InputID: TelemetrySession],
        appSpeedUnit: SpeedUnitSetting, regionalSpeedUnit: SpeedDisplayUnit? = nil
    ) -> UnitResolver {
        let session = dataInputID(for: object, in: project).flatMap { sessions[$0] }
        return UnitResolver(
            app: appSpeedUnit, project: project.settings.speedUnit,
            automatic: session.flatMap(recordedSpeedUnit(of:)),
            regional: project.settings.legacyAutomaticUnits ? nil : regionalSpeedUnit)
    }

    /// #89's chain for every channel of one object's data input: which unit each is drawn in, and
    /// what it is labelled with.
    ///
    /// Speed keeps the chain #75 gave it — the object's own pin still wins — with the attribute
    /// table slotted in beneath it, so that a display unit set for Speed in the table is honoured
    /// while a project saved before the table existed resolves exactly as it always did. Every
    /// other attribute has no object-level pin yet, so the table is the whole of its chain.
    public static func displayUnits(
        for object: DisplayObject, in project: Project, sessions: [InputID: TelemetrySession],
        appSpeedUnit: SpeedUnitSetting, regionalSpeedUnit: SpeedDisplayUnit? = nil,
        globalAttributeMappings: AttributeMappingTable
    ) -> DisplayUnits {
        guard let inputID = dataInputID(for: object, in: project), let session = sessions[inputID] else {
            return DisplayUnits()
        }
        let mappings = AttributeMappingResolver(
            global: globalAttributeMappings, project: project.settings.attributeMappings,
            input: project.input(inputID)?.dataSettings?.attributeMappings ?? AttributeMappingTable())
        let speed = unitResolver(
            for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
            regionalSpeedUnit: regionalSpeedUnit)

        // What this object pinned for its own channels, which outranks the table. Applied per
        // channel rather than to the whole session: a graph of speed and rpm drawing "mph" means
        // mph for the speed trace, and the rpm trace is simply not convertible into it.
        let ownChannels = Set(object.kind.displayChannels)
        let pinnedByObject = object.displayUnit.map { TelemetryUnit(parsing: $0) }

        var conversions: [String: DisplayUnits.Conversion] = [:]
        for channel in session.channels.values {
            let identifier = channel.role.identifier
            let own = ownChannels.contains(identifier) ? pinnedByObject : nil
            let requested = own ?? mappings.resolved(identifier).displayUnit.map { TelemetryUnit(parsing: $0) }
            // Only a unit these values can actually become. A pin that does not apply — "bar" on
            // the speed trace of a graph whose other series is a pressure — has to fall through
            // rather than relabel a number that never converted.
            let chosen = requested.flatMap { channel.unit.convert(0, to: $0) != nil ? $0 : nil }
            if ChannelValue.isSpeed(identifier) {
                // The object's own pin outranks the table, as it always has; below it the table
                // speaks, and below that #75's project and app preferences. A speed object still
                // pins through `speedUnit`, so that the label keeps the spelling it was saved with.
                let pinned = object.kind.speedUnit.pinned
                let unit = pinned.map(TelemetryUnit.init(speed:)) ?? chosen
                let fallback = speed.speed(object.kind.speedUnit)
                conversions[identifier] = DisplayUnits.Conversion(
                    from: channel.unit, to: unit ?? TelemetryUnit(speed: fallback),
                    // A project saved before #792 spells km/h "kph" wherever #75's chain answered,
                    // as it always drew it; a new one spells it "km/h", as every screen does.
                    label: unit == nil || pinned != nil
                        ? (project.settings.legacyKphLabel ? fallback.rawValue : fallback.symbol) : nil)
            } else if let chosen {
                conversions[identifier] = DisplayUnits.Conversion(from: channel.unit, to: chosen)
            }
        }
        return DisplayUnits(conversions)
    }

    /// How `inputID`'s speed is shown on screen, for a readout beside the picture such as
    /// Synchronize's (#792): as the first visible object of that input that draws speed draws it,
    /// else as an object of it that has not chosen a unit would. `nil` without the input's data.
    public static func shownSpeed(
        of inputID: InputID, in project: Project, sessions: [InputID: TelemetrySession],
        appSpeedUnit: SpeedUnitSetting, regionalSpeedUnit: SpeedDisplayUnit? = nil,
        globalAttributeMappings: AttributeMappingTable = AttributeMappingTable()
    ) -> DisplayUnits.Conversion? {
        guard let session = sessions[inputID], let channel = session[.speed] else { return nil }
        let drawsSpeed = project.displayObjects.first {
            $0.isVisible && dataInputID(for: $0, in: project) == inputID
                && $0.kind.displayChannels.contains("speed")
        }
        let object =
            drawsSpeed
            ?? DisplayObject.makeDefault(
                kind: .textData(TextDataParams(channel: "speed", label: "")), inputID: inputID, index: 0)
        let units = displayUnits(
            for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
            regionalSpeedUnit: regionalSpeedUnit, globalAttributeMappings: globalAttributeMappings)
        return units.conversion(for: channel.role.identifier)
            ?? DisplayUnits.Conversion(from: channel.unit, to: channel.unit)
    }

    /// Overlay drawings in draw order for all visible non-video objects.
    public static func overlays(
        for project: Project,
        objects: [DisplayObject]? = nil,
        sessions: [InputID: TelemetrySession],
        images: [InputID: LoadedImage] = [:],
        cache: RenderCache = RenderCache(),
        scriptRenderer: ScriptRendererFactory? = nil,
        mapBackgrounds: [MapBackgroundRequest: MapBackground] = [:],
        appSpeedUnit: SpeedUnitSetting = .automatic,
        regionalSpeedUnit: SpeedDisplayUnit? = nil,
        globalAttributeMappings: AttributeMappingTable = AttributeMappingTable(),
        lapComparison: LapTimeWarp? = nil,
        coaching: [InputID: CoachingTrack] = [:],
        personalBests: [InputID: LapProfile] = [:],
        extraDetails: [String: String] = [:],
        mapColorRamp: ColorRamp = .standard
    ) -> [any OverlayDrawing] {
        let details = extraDetails.isEmpty ? project.details : project.details.adding(extraDetails)
        return (objects ?? project.displayObjects).compactMap { object -> (any OverlayDrawing)? in
            guard object.isVisible, object.kind.isOverlay else { return nil }
            let input = object.inputID.flatMap(project.input)
            let dataInputID = dataInputID(for: object, in: project)
            let sampler = dataInputID.flatMap { sessions[$0] }.map(TelemetrySampler.init)
            let sync = (object.kind.needsImage ? project.dataInputs.first?.sync : input?.sync) ?? .identity
            // #75's and #89's chains, resolved here so every renderer is handed units it can
            // convert with rather than settings that may still say "automatic".
            let resolver = unitResolver(
                for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
                regionalSpeedUnit: regionalSpeedUnit)
            let context = ObjectContext(
                objectID: object.id, frame: object.frame, opacity: object.opacity, sampler: sampler, sync: sync,
                cache: cache, speedUnit: resolver.speed(object.kind.speedUnit),
                units: displayUnits(
                    for: object, in: project, sessions: sessions, appSpeedUnit: appSpeedUnit,
                    regionalSpeedUnit: regionalSpeedUnit, globalAttributeMappings: globalAttributeMappings),
                typeface: typeface(for: object, in: project), textScale: object.textScale ?? 1,
                lapComparison: lapComparison, followsComparedLap: object.followsComparedLap,
                coaching: dataInputID.flatMap { coaching[$0] },
                personalBest: dataInputID.flatMap { personalBests[$0] },
                legacyBestLapPhrase: project.settings.legacyBestLapPhrase)
            let image =
                object.inputID.flatMap { images[$0] }
                ?? object.kind.gaugeParams?.faceImageInputID.flatMap { images[$0] }
            if case .scripted(let params) = object.kind { return scriptRenderer?(params, context) }
            if case .trackMap(let params) = object.kind {
                let session = dataInputID.flatMap { sessions[$0] }
                let request = session.flatMap { MapBackgroundRequest(session: $0, style: params.background) }
                let second = params.secondInputID.flatMap { id -> SecondVehicle? in
                    guard let session = sessions[id], let input = project.input(id) else { return nil }
                    return SecondVehicle(sampler: TelemetrySampler(session: session), sync: input.sync)
                }
                return TrackMapRenderer(
                    context: context, params: params, second: second,
                    background: request.flatMap { mapBackgrounds[$0] }, ramp: mapColorRamp)
            }
            return renderer(for: object.kind.filling(details), context: context, image: image)
        }
    }

    /// #118's chain: the object's own font, then the project's. `nil` leaves the object in the
    /// fonts it draws in by itself.
    public static func typeface(for object: DisplayObject, in project: Project) -> Typeface? {
        object.typeface ?? project.settings.typeface
    }

    /// The map imagery every track map in `project` needs, given the loaded sessions.
    public static func mapBackgroundRequests(for project: Project, sessions: [InputID: TelemetrySession])
        -> Set<MapBackgroundRequest>
    {
        var requests = Set<MapBackgroundRequest>()
        for object in project.displayObjects {
            guard case .trackMap(let params) = object.kind, params.background != .none, let inputID = object.inputID,
                let session = sessions[inputID],
                let request = MapBackgroundRequest(session: session, style: params.background)
            else { continue }
            requests.insert(request)
        }
        return requests
    }

    public static func renderer(
        for kind: DisplayObjectKind, context: ObjectContext, image: LoadedImage? = nil
    ) -> (any OverlayDrawing)? {
        switch kind {
        case .video: nil
        case .speedometer(let params), .tachometer(let params), .gauge(let params):
            // A speed's scale in the unit it is drawn in, whatever unit its numbers are in (#699).
            GaugeRenderer(
                context: context, params: params.drawn(in: context.speedUnit),
                faceImage: params.faceImageInputID == nil ? nil : image)
        case .trackMap(let params): TrackMapRenderer(context: context, params: params)
        case .gForce(let params): GForceRenderer(context: context, params: params)
        case .timer(let params): TimerRenderer(context: context, params: params)
        case .textData(let params): TextDataRenderer(context: context, params: params)
        case .shape(let params): ShapeRenderer(context: context, params: params)
        case .text(let params): TextRenderer(context: context, params: params)
        case .image(let params): ImageRenderer(context: context, params: params, image: image)
        case .bar(let params): BarRenderer(context: context, params: params.drawn(in: context.speedUnit))
        case .graph(let params): GraphRenderer(context: context, params: params)
        case .gear(let params): GearRenderer(context: context, params: params)
        case .lapCounter(let params): LapCounterRenderer(context: context, params: params)
        case .indicator(let params): IndicatorRenderer(context: context, params: params)
        case .lapPanel(let params): LapPanelRenderer(context: context, params: params)
        case .statCard(let params): StatCardRenderer(context: context, params: params)
        case .sectorPanel(let params): SectorPanelRenderer(context: context, params: params)
        case .cornerCallout(let params): CornerCalloutRenderer(context: context, params: params)
        case .steeringWheel(let params): SteeringWheelRenderer(context: context, params: params)
        case .scripted: nil  // needs the Scripting module; see `overlays(scriptRenderer:)`
        }
    }
}
