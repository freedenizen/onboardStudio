import AVFoundation
import CoreGraphics
import Foundation
import GPMFKit
import Importers
import ProjectModel
import RenderKit
import Scripting
import TelemetryKit

/// Loads a project's media and data files and compiles them into an AVFoundation composition
/// with overlays. The single entry point for both the CLI and the app.
public enum ProjectCompiler {
    public struct LoadedProject: Sendable {
        public var project: Project
        public var location: ProjectLocation
        public var sessions: [InputID: TelemetrySession]
        public var mediaInfo: [InputID: MediaInfo]
        /// Playable URL per video input (differs from the source when ffmpeg converted it).
        public var mediaURLs: [InputID: URL]
        /// Playable URLs of the following clips of a sequence, per video input.
        public var clipURLs: [InputID: [URL]] = [:]
        /// The camera's orientation through each video input that is steadied from its motion data
        /// (#262), on the input's own time axis — chapters placed where they play.
        public var orientations: [InputID: CameraOrientationTrack] = [:]
        /// How the picture of each video steadied from the picture itself moved (#264), measured
        /// beforehand and kept; chapters joined where they play. Absent until measured.
        public var pictureMotions: [InputID: PictureMotionTrack] = [:]
        /// Where each file of a multi-file recording falls on its input's media timeline. Empty
        /// for single-file inputs, so callers can treat "no chapters" as "nothing to show".
        public var chapters: [InputID: [ChapterSpan]] = [:]
        public var images: [InputID: LoadedImage]
        /// Inputs that could not be loaded (missing or unreadable files) with the reason; the
        /// rest of the project still renders so the user can relink them.
        public var problems: [InputID: String]
        /// Map imagery for track maps with a background style, keyed by the window they cover.
        public var mapBackgrounds: [MapBackgroundRequest: MapBackground]
        /// The global attribute mapping the sessions were imported under. It lives in preferences,
        /// not in the project, so it has to be remembered here to know when a session is stale.
        public var globalAttributeMappings = AttributeMappingTable()
        /// Every lap of each data input against the project's coaching reference (#323), read
        /// once here and handed to the renderers; empty when nothing in the project draws from it.
        public var coaching: [InputID: CoachingTrack] = [:]
        /// The personal-best lap at the data's circuit, per data input, for a timer measuring
        /// against it (#351); and the logbook's text keys for the project's details.
        public var personalBests: [InputID: LapProfile] = [:]
        public var derivedDetails: [String: String] = [:]
        /// How the laps above that come from the Logbook were read, for the inputs that follow its
        /// attribute mapping (#933) or its laps (#934): the coaching reference and the personal best of each.
        var coachingReadings: [InputID: LogbookLapReading] = [:]
        var personalBestReadings: [InputID: LogbookLapReading] = [:]
        /// The session of the Logbook the coaching reference and the personal best of each input are from,
        /// whatever chain the input has, when that session's file as a video reads it has laps.
        var coachingHolders: [InputID: UUID] = [:]
        var personalBestHolders: [InputID: UUID] = [:]
        /// What was measured of each session's channels, once, when it was loaded (#973). Read it
        /// through `channelSummaries`, which knows whether it is still about the session.
        var measuredChannels: [InputID: ChannelMeasurement] = [:]

        public init(
            project: Project,
            location: ProjectLocation,
            sessions: [InputID: TelemetrySession],
            mediaInfo: [InputID: MediaInfo],
            mediaURLs: [InputID: URL] = [:],
            images: [InputID: LoadedImage] = [:],
            problems: [InputID: String] = [:],
            mapBackgrounds: [MapBackgroundRequest: MapBackground] = [:]
        ) {
            self.project = project
            self.location = location
            self.sessions = sessions
            self.mediaInfo = mediaInfo
            self.mediaURLs = mediaURLs
            self.images = images
            self.problems = problems
            self.mapBackgrounds = mapBackgrounds
            measureChannels()
        }
    }

    /// Where the logbook is read from for `{pb}` and the personal-best timer (#351): the user's
    /// unless the app points elsewhere, as it does under UI tests. Set once, at launch.
    nonisolated(unsafe) public static var logbookDirectory: URL?

    /// A logbook for the work running inside `ProjectCompiler.$scopedLogbookDirectory.withValue`
    /// only (#431): a test's own folder, without repointing the process-wide one that a suite
    /// running alongside reads.
    @TaskLocal public static var scopedLogbookDirectory: URL?

    /// The logbook a compile reads: the scoped one, else the process-wide one.
    public static var effectiveLogbookDirectory: URL? { scopedLogbookDirectory ?? logbookDirectory }

    /// The circuits' definitions, for a lap of another session read as the Logbook lists it (#934): the user's
    /// unless the app points elsewhere, as it does under UI tests. Set once, at launch.
    nonisolated(unsafe) public static var trackLibrary = TrackLibrary(builtIn: TrackLibrary.bundled)

    /// Those of the work running inside `$scopedTrackLibrary.withValue` only.
    @TaskLocal static var scopedTrackLibrary: TrackLibrary?

    /// The definitions a compile reads. A Logbook of its own has none of the user's with it.
    static var effectiveTrackLibrary: TrackLibrary? {
        scopedTrackLibrary ?? (scopedLogbookDirectory == nil ? trackLibrary : nil)
    }

    /// Reads the project file and imports every data input.
    public static func load(_ url: URL) async throws -> LoadedProject {
        let location = ProjectLocation(url)
        let project = try location.load()
        return try await load(project, location: location)
    }

    /// Imports data, prepares and probes media, and loads images. Pass `previous` to reuse the
    /// results for inputs whose source and settings have not changed (the app calls this on every
    /// edit). An input whose file is missing or unreadable is recorded in `problems` instead of
    /// failing the whole load, so the project still opens and the file can be relinked.
    /// `globalAttributeMappings` defaults to the one in preferences; a test passes its own.
    public static func load(
        _ project: Project, location: ProjectLocation, reusing previous: LoadedProject? = nil,
        globalAttributeMappings: AttributeMappingTable? = nil
    ) async throws -> LoadedProject {
        var loaded = LoadedProject(project: project, location: location, sessions: [:], mediaInfo: [:])
        let global =
            globalAttributeMappings
            ?? AttributeMappingTable(json: UserDefaults.standard.value(for: Preferences.attributeMappings))
        loaded.globalAttributeMappings = global
        for input in project.inputs {
            let url = location.resolve(input.source)
            let unchanged = isUnchanged(input, in: project, since: previous, global: global)
            do {
                guard FileManager.default.fileExists(atPath: url.path) else { throw LoadError.missingFile(url) }
                if InputPlanning.isFolder(url) { throw LoadError.folder(url) }
                switch input.kind {
                case .data(let settings):
                    if unchanged, let cached = previous?.sessions[input.id] {
                        loaded.sessions[input.id] = cached
                    } else {
                        loaded.sessions[input.id] = Diagnostics.imported(
                            try importData(
                                at: url, settings: settings,
                                mappings: attributeMappings(for: settings, in: project, global: global)),
                            from: url)
                    }
                case .video, .audio:
                    try await loadMedia(input, url: url, unchanged: unchanged, previous: previous, into: &loaded)
                case .image:
                    if unchanged, let cached = previous?.images[input.id] {
                        loaded.images[input.id] = cached
                    } else {
                        loaded.images[input.id] = try LoadedImage.load(url)
                    }
                }
            } catch {
                loaded.problems[input.id] = Diagnostics.failedToLoad(url, error)
            }
        }
        loaded.markTraffic()
        loaded.measureChannels(reusing: previous)
        for request in RenderPlanner.mapBackgroundRequests(for: project, sessions: loaded.sessions) {
            if let cached = previous?.mapBackgrounds[request] {
                loaded.mapBackgrounds[request] = cached
            } else if let fetched = await MapSnapshotService.shared.background(for: request) {
                loaded.mapBackgrounds[request] = fetched
            }
        }
        if project.needsCoaching {
            loaded.coachingReadings = CoachingTracks.readings(for: project, allSessions: global)
            (loaded.coaching, loaded.coachingHolders) = CoachingTracks.makeWithHolders(
                for: project, sessions: loaded.sessions, readings: loaded.coachingReadings, previous: previous)
        }
        if project.usesLogbookKeys || project.needsPersonalBest {
            let derived = LogbookDerived.make(
                for: loaded, logbook: Logbook(directory: effectiveLogbookDirectory), previous: previous)
            loaded.derivedDetails = derived.details
            loaded.personalBestReadings = derived.readings
            loaded.personalBests = derived.personalBests
            loaded.personalBestHolders = derived.holders
        }
        return loaded
    }

    /// Prepares and probes the following clips of a sequence: the summed duration is added to the
    /// first file's info (everything else, orientation included, comes from the first file).
    /// The result of preparing a sequence's following clips.
    struct LoadedClips {
        /// Playable URL per clip, in order.
        var urls: [URL] = []
        /// Seconds the clips add to the input, gaps included.
        var duration: Double = 0
        /// Seconds of each clip's file that actually play, after its own trim.
        var played: [Double] = []
    }

    /// Whether what `previous` loaded for `input` is still right: nothing that shaped it changed.
    /// A data input's attribute mapping shapes its session and need not live on the input: the project's
    /// is compared too — without it, correcting a project mapping left every imported session reading
    /// its old columns and units — and the global one, without which a mapping made for all projects left
    /// an open project reading its old columns until it was reopened (#214). They are compared as the
    /// chain in force, by what it reads: the unit a value is shown in reads no file again (#933).
    static func isUnchanged(
        _ input: Input, in project: Project, since previous: LoadedProject?, global: AttributeMappingTable
    ) -> Bool {
        guard let previous, let before = previous.project.input(input.id), before.source == input.source,
            previous.problems[input.id] == nil
        else { return false }
        guard case .data(let old) = before.kind, case .data(let new) = input.kind else {
            return before.kind == input.kind
        }
        let was = attributeMappings(for: old, in: previous.project, global: previous.globalAttributeMappings)
        let now = attributeMappings(for: new, in: project, global: global)
        return readsTheSame(old, new) && was.folded.readingKey == now.folded.readingKey
    }

    /// Whether two settings read a file into the same session, their attribute mappings aside. The circuit's
    /// edges (#918) are drawn and not read, so taking them reads no file again.
    private static func readsTheSame(_ before: DataInputSettings, _ now: DataInputSettings) -> Bool {
        guard before.readsAsOtherLogger == now.readsAsOtherLogger else { return false }
        var old = before
        old.trackEdges = now.trackEdges
        old.attributeMappings = now.attributeMappings
        old.logbookMapping = now.logbookMapping
        old.mappingDetached = now.mappingDetached
        old.processingDetached = now.processingDetached
        old.isProcessingUnanswered = now.isProcessingUnanswered
        old.isLineUpUnanswered = now.isLineUpUnanswered
        // The marks go onto the session once it is read (`markTraffic()`).
        (old.legacyOwnTraffic, old.sessionTraffic) = (now.legacyOwnTraffic, now.sessionTraffic)
        // Where the file sits is its sync.
        (old.followsLogbookLineUp, old.logbookLineUp) = (now.followsLogbookLineUp, now.logbookLineUp)
        // Whose settings they are decides whether the file is read as recorded: its positions, the speed its runs are
        // told apart by and the rating of its GPS. Only where none of them can differ is it the same session.
        if now.readsAlikeAsRecorded { old.followsLogbookProcessing = now.followsLogbookProcessing }
        return old == now
    }

    static func loadClips(_ clips: [VideoClip], location: ProjectLocation) async throws -> LoadedClips {
        var result = LoadedClips()
        for clip in clips {
            let clipURL = location.resolve(clip.source)
            guard FileManager.default.fileExists(atPath: clipURL.path) else { throw LoadError.missingFile(clipURL) }
            let playable = try await FFmpegBridge.prepare(clipURL)
            let full = try await MediaProbe.probe(playable).duration
            let clipPlayed = min(clip.trim.end ?? full, full) - min(max(clip.trim.start ?? 0, 0), full)
            result.duration += max(0, clip.gapBefore) + clip.sequenceDuration(played: clipPlayed)
            result.played.append(max(0, clipPlayed))
            result.urls.append(playable)
        }
        return result
    }

    public enum LoadError: Error, CustomStringConvertible {
        case missingFile(URL)
        /// The input is a folder, which no importer reads (#466).
        case folder(URL)
        case noPlayableVideo

        public var description: String {
            switch self {
            case .missingFile(let url): "File not found: \(url.path)"
            case .folder(let url):
                "“\(url.lastPathComponent)” is a folder, not a file. Remove it and add the files inside it."
            case .noPlayableVideo: "The video has no clip that can be opened."
            }
        }
    }
}

// Kept out of the enum's body, which SwiftLint holds to 250 lines.
extension ProjectCompiler {
    /// Rebuilds only the plan (overlays + layer frames) on an existing compiled composition.
    public static func replan(_ compiled: CompiledComposition, for loaded: LoadedProject) -> CompiledComposition {
        let project = loaded.project
        let videoInputIDs = project.inputs.filter(\.kind.isVideo).map(\.id)
        var trackIDs: [InputID: Int32] = [:]
        for (index, inputID) in videoInputIDs.enumerated() where index < compiled.trackIDs.count {
            trackIDs[inputID] = compiled.trackIDs[index]
        }
        return compiled.replacingPlans(
            timedPlans(
                for: loaded, trackIDs: trackIDs, sourceTransforms: { compiled.sourceTransforms(at: $0) },
                orientationChanges: compiled.orientationChangeTimes, duration: compiled.duration,
                comparedTrackID: compiled.comparedTrackID))
    }

    /// One plan per timeline cut point, with the objects resolved for that segment.
    static func timedPlans(
        for loaded: LoadedProject, trackIDs: [InputID: Int32],
        sourceTransforms: @escaping (Double) -> [Int32: CGAffineTransform], orientationChanges: [Double] = [],
        duration: Double, comparedTrackID: Int32? = nil
    ) -> [TimedPlan] {
        let project = loaded.project
        let cache = RenderCache()
        let lapComparison = LapTimeWarp(project.lapComparison, project: project, sessions: loaded.sessions)
        let stabilisationPaths = stabilisationPaths(for: loaded)
        // A plan per timeline cut and per orientation change (a chapter shot the other way up).
        let cuts = Set(project.timeline.cutPoints(duration: duration) + orientationChanges.filter { $0 < duration })
        return cuts.sorted().map { start in
            let objects = project.displayObjects(at: start)
            let sourceTransforms = sourceTransforms(start)
            let overlays = RenderPlanner.overlays(
                for: project, objects: objects, sessions: loaded.sessions, images: loaded.images, cache: cache,
                scriptRenderer: { params, context in ScriptedRenderer(context: context, params: params) },
                mapBackgrounds: loaded.mapBackgrounds,
                // The app-wide level of #75's chain. Read here rather than in `RenderPlanner` so
                // the planner stays a pure function of what it is given, which is what lets the
                // render tests pin a unit without touching the running app's settings.
                appSpeedUnit: SpeedUnitSetting(
                    rawValue: UserDefaults.standard.value(for: Preferences.speedUnit)) ?? .automatic,
                // The region's road unit, for a file that recorded metres per second (#464); read
                // here for the same reason.
                regionalSpeedUnit: .regional(),
                // #89's global level, read here for the same reason, so the planner stays a pure
                // function of what it is given.
                globalAttributeMappings: AttributeMappingTable(
                    json: UserDefaults.standard.value(for: Preferences.attributeMappings)),
                lapComparison: lapComparison, coaching: loaded.coaching, personalBests: loaded.personalBests,
                extraDetails: loaded.derivedDetails,
                // Every map's channel colours (#561), read here for the same reason.
                mapColorRamp: ColorRamp(preferenceText: UserDefaults.standard.value(for: Preferences.mapColorRamp)))
            let layers = RenderPlanner.videoLayers(
                for: project, objects: objects, trackIDs: trackIDs, sourceTransforms: sourceTransforms,
                comparedTrackID: comparedTrackID, stabilisationPaths: stabilisationPaths, lapComparison: lapComparison)
            let plan = RenderPlan(
                outputWidth: project.settings.outputWidth, outputHeight: project.settings.outputHeight,
                frameRate: project.settings.frameRate, videoLayers: layers, overlays: overlays,
                overlayOpacity: project.settings.overlayOpacity)
            return TimedPlan(start: start, plan: plan)
        }
    }

    /// Builds the composition: video inputs become tracks and layers; data objects become overlays.
    /// `adding` retimes play on top of the project's own (#442): a corner clip's slow braking zone.
    public static func compile(_ loaded: LoadedProject, adding retimes: [Retime] = []) async throws
        -> CompiledComposition
    {
        let project = loaded.project
        var specs: [VideoInputSpec] = []
        var specInputIDs: [InputID] = []
        for input in project.inputs {
            guard case .video(let settings) = input.kind, loaded.problems[input.id] == nil else { continue }
            // Gyroflow's stabilised copies stand in for the picture when they are all there (#263).
            let steadied = gyroflowPictures(for: input, settings: settings, in: loaded)
            specs.append(
                VideoInputSpec(
                    url: steadied?.first ?? loaded.mediaURLs[input.id] ?? loaded.location.resolve(input.source),
                    clips: settings.clips.enumerated().map { index, clip in
                        ClipSpec(
                            url: steadied.map { $0[index + 1] } ?? loaded.clipURLs[input.id]?[index]
                                ?? loaded.location.resolve(clip.source),
                            trim: clip.trim, gapBefore: clip.gapBefore, speed: clip.speed)
                    },
                    sync: input.sync, trim: settings.trim, frame: .full, includeAudio: settings.includeAudio,
                    audio: settings.audio))
            specInputIDs.append(input.id)
        }
        guard !specs.isEmpty else { throw LoadError.noPlayableVideo }
        var compiled = try await CompositionBuilder.build(
            videos: specs, overlays: [], outputWidth: project.settings.outputWidth,
            outputHeight: project.settings.outputHeight, frameRate: project.settings.frameRate,
            duration: project.settings.duration)
        // Replace the builder's one-layer-per-input default with the project's objects per segment.
        var trackIDs: [InputID: Int32] = [:]
        for (index, inputID) in specInputIDs.enumerated() where index < compiled.trackIDs.count {
            trackIDs[inputID] = compiled.trackIDs[index]
        }
        // The compared lap's picture, retimed to stay level with the lap playing (#154).
        if let settings = project.lapComparison,
            let warp = LapTimeWarp(settings, project: project, sessions: loaded.sessions),
            let index = specInputIDs.firstIndex(of: settings.comparedLap.videoInputID)
        {
            let layer = try await CompositionBuilder.insertWarped(
                specs[index], warp: warp, duration: compiled.duration, into: compiled.composition)
            compiled = compiled.addingComparedTrack(layer)
        }
        // Retimed last, so the compared lap's track is slowed and held with the rest (#442).
        compiled = compiled.retimed(
            by: TimeMap(retimes: project.retimes + retimes, projectDuration: compiled.duration))
        let result = compiled
        return result.replacingPlans(
            timedPlans(
                for: loaded, trackIDs: trackIDs, sourceTransforms: { result.sourceTransforms(at: $0) },
                orientationChanges: result.orientationChangeTimes, duration: result.duration,
                comparedTrackID: result.comparedTrackID))
    }
}

extension ProjectCompiler {
    /// Whether `compile` must rebuild the media composition (inputs or timing changed) rather than
    /// just swapping overlays and layer frames.
    public static func needsRecompile(from old: Project, to new: Project) -> Bool {
        if old.settings.withoutFraming != new.settings.withoutFraming || old.inputs.count != new.inputs.count {
            return true
        }
        // Gyroflow's copies replace the media the video track reads (#263).
        if gyroflowPicturesChanged(from: old, to: new) { return true }
        // The compared lap's picture is a track cut to the laps compared (#154).
        if old.lapComparison != new.lapComparison { return true }
        // Retimes scale the media composition itself (#442).
        if old.retimes != new.retimes { return true }
        for (a, b) in zip(old.inputs, new.inputs) {
            if a.id != b.id || a.source != b.source || a.sync != b.sync { return true }
            switch (a.kind, b.kind) {
            case (.video(let x), .video(let y)):
                // Picture settings are applied by the compositor (replan); timing and audio are not.
                if x.trim != y.trim || x.includeAudio != y.includeAudio || x.audio != y.audio || x.clips != y.clips {
                    return true
                }
            case (.data(var x), .data(let y)):
                // Whose processing it is to have was asked and answered (#935), which changes nothing read or shown.
                x.isProcessingUnanswered = y.isProcessingUnanswered
                x.isLineUpUnanswered = y.isLineUpUnanswered
                // A corner marked changes what is drawn, and not what plays (#937).
                (x.legacyOwnTraffic, x.sessionTraffic) = (y.legacyOwnTraffic, y.sessionTraffic)
                // Whose line-up it has (#936) is told by its sync, compared above.
                (x.followsLogbookLineUp, x.logbookLineUp) = (y.followsLogbookLineUp, y.logbookLineUp)
                if x != y { return true }
            case (.image, .image), (.audio, .audio):
                if a.kind != b.kind { return true }
            default:
                return true
            }
        }
        return false
    }
}
