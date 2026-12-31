import ArgumentParser
import Foundation
import MediaKit
import ProjectModel
import RenderKit

struct Render: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Render a video through the Onboard Studio pipeline with a burned-in timestamp.",
        discussion: """
            Re-encodes the input clip via the same AVFoundation composition and custom compositor the
            app uses for preview and export. Useful for verifying the pipeline and for sync checks.
            """)

    @Option(name: .long, help: "Input clip (MP4/MOV). Mutually exclusive with --project.")
    var video: String?

    @Option(name: .long, help: "An .onboardproj package or project.json to render with all its display objects.")
    var project: String?

    @Option(name: .long, help: "Output .mp4 path.")
    var out: String

    @Option(name: .long, help: "Time range of the video to export as start:end seconds, e.g. 0:3.")
    var range: String?

    @Option(name: .long, help: "Output preset: 720p, 1080p, 4k. Defaults to the input's size.")
    var preset: String?

    @Option(name: .long, help: "Output width in pixels (overrides preset).")
    var width: Int?

    @Option(name: .long, help: "Output height in pixels (overrides preset).")
    var height: Int?

    @Option(name: .long, help: "Output frame rate. Defaults to the input's.")
    var fps: Double?

    @Option(
        name: .long, help: "Video codec: h264, hevc, hevcAlpha or proRes4444 (the alpha codecs write .mov).")
    var codec: ExportSettings.VideoCodec?

    @Option(
        name: .long,
        help: """
            Laps of the first data input to export (--project only): first:last for one file, or "each" for \
            one file per lap in the --out folder, named "<video> – Lap N".
            """)
    var laps: String?

    @Option(
        name: .long,
        help: """
            Corners of the coaching lap to export, one file each into the --out folder (--project only): "all", or \
            "opportunities" for the corners that lost time against the reference, biggest loss first.
            """)
    var corners: String?

    @Option(
        name: .long,
        help: """
            With --corners: play each corner from its brake point to its slowest point at this rate, picture and \
            gauges alike, sound muted (0.5 = half speed).
            """)
    var slowBraking: Double?

    @Option(
        name: .long,
        help: """
            With --corners: hold the whole frame for this many seconds when the lap reaches the spot where the \
            reference lap braked, as a sight picture.
            """)
    var holdReference: Double?

    @Flag(
        name: .long,
        help: """
            Write the coaching debrief as one video (--project only): a title card, the corners of the coaching lap \
            that lost the most time, each in the video's layout, and a closing card with what to try next.
            """)
    var debrief = false

    @Option(name: .long, help: "With --debrief: how many corners to include (default 3).")
    var debriefCorners = 3

    @Flag(name: .long, help: "With --debrief: the system voice reads the cards and the notes over the picture.")
    var narrate = false

    @Flag(name: .long, help: "With --laps each: also the out-lap and in-lap, which do not start or end at the line.")
    var includePartialLaps = false

    @Option(name: .long, help: "With --laps each: leave out laps slower than the best by more than this percent.")
    var skipSlowerThan: Double?

    @Option(
        name: .long, help: "Behind the overlays: video (default), key:#RRGGBB or transparent (both drop the clips).")
    var background: String?

    @Option(
        name: .long,
        help:
            "Apply a template before rendering: an .onboardtemplate file or a built-in name such as \"Glass Cockpit\".")
    var template: String?

    @Option(name: .long, help: "Video bitrate in kbit/s.")
    var bitrate: Int?

    @Option(name: .long, help: "Seconds into the input clip where the video's time 0 starts.")
    var startPosition: Double = 0

    @Option(name: .long, help: "Playback speed multiplier (1 = normal, 2 = double).")
    var speed: Double = 1

    @Flag(name: .long, help: "Drop the audio track.")
    var noAudio = false

    @Flag(name: .long, help: "Tag the output as a 360° equirectangular video (spherical metadata).")
    var spherical = false

    @Flag(name: .long, help: "Do not draw the timestamp overlay.")
    var noTimestamp = false

    @Flag(name: .long, help: "Print progress as JSON lines.")
    var json = false

    func printInput(_ url: URL, info: MediaInfo) {
        let inputSize = "\(info.width)x\(info.height) @ \(fmt(info.nominalFrameRate)) fps"
        print("Input:    \(url.lastPathComponent)  \(inputSize), \(fmt(info.duration)) s")
    }

    func run() async throws {
        let outputURL = URL(fileURLWithPath: out)
        var exportRange = try range.map(Self.parseRange)
        var compiled: CompiledComposition
        var settings: ExportSettings
        var batch: [BatchFile] = []
        var debriefPlan: (plan: DebriefPlan, project: Project)?
        var loadedProject: ProjectCompiler.LoadedProject?
        if let project {
            guard video == nil else { throw ValidationError("Use either --video or --project, not both.") }
            let result = try await loadProject(project, range: exportRange)
            compiled = result.compiled
            settings = result.settings
            exportRange = result.range
            batch = result.batch
            debriefPlan = result.debrief
            loadedProject = result.loaded
        } else {
            guard let video else { throw ValidationError("Provide --video or --project.") }
            let inputURL = URL(fileURLWithPath: video)
            let info = try await MediaProbe.probe(inputURL)
            guard info.hasVideo else { throw ValidationError("\(video) has no video track.") }
            settings = try resolveSettings(info: info)
            let spec = VideoInputSpec(
                url: inputURL, sync: SyncSettings(startPositionInInput: startPosition, playSpeed: speed),
                includeAudio: !noAudio)
            let overlays: [any OverlayDrawing] =
                noTimestamp ? [] : [TimestampOverlay(label: inputURL.lastPathComponent)]
            compiled = try await CompositionBuilder.build(
                videos: [spec], overlays: overlays, outputWidth: settings.width, outputHeight: settings.height,
                frameRate: settings.frameRate)
            if !json { printInput(inputURL, info: info) }
        }

        settings.spherical = settings.spherical || spherical
        if let background {
            settings.background = try Self.parseBackground(background)
            settings = settings.reconciled
            compiled = ProjectCompiler.prepareForExport(compiled, settings: settings)
        }

        if !json {
            let outputSize = "\(settings.width)x\(settings.height) @ \(fmt(settings.frameRate)) fps"
            let encoding = "\(settings.codec.rawValue) \(settings.videoBitrate / 1000) kbit/s"
            print("Output:   \(outputURL.lastPathComponent)  \(outputSize), \(encoding)")
            let rangeText = exportRange.map { ", exporting \(fmt($0.lowerBound))–\(fmt($0.upperBound)) s" } ?? ""
            print("Video:    \(fmt(compiled.duration)) s\(rangeText)")
        }

        if let debriefPlan {
            try await exportDebrief(
                debriefPlan.plan, of: debriefPlan.project, compiled, settings: settings, to: outputURL)
            return
        }
        guard !batch.isEmpty, let project else {
            try await export(compiled, settings: settings, range: exportRange, to: outputURL)
            return
        }
        try await exportBatch(batch, of: project, from: (compiled, loadedProject), settings: settings, to: outputURL)
    }

    /// One file per lap (#150) or per corner (#326), into the --out folder. A retimed corner clip
    /// is its own composition: its retimes scale the media (#360).
    private func exportBatch(
        _ batch: [BatchFile], of project: String,
        from source: (compiled: CompiledComposition, loaded: ProjectCompiler.LoadedProject?),
        settings: ExportSettings, to outputURL: URL
    ) async throws {
        let (compiled, loaded) = source
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        let base = URL(fileURLWithPath: project).deletingPathExtension().lastPathComponent
        for file in batch {
            let url = outputURL.appending(path: "\(base) – \(file.title).\(settings.fileExtension)")
            if !json { print("\(file.title): \(fmt(file.range.lowerBound))–\(fmt(file.range.upperBound)) s") }
            var fileCompiled = compiled
            if !file.retimes.isEmpty, let loaded {
                fileCompiled = try await ProjectCompiler.compile(loaded, adding: file.retimes)
                if background != nil {
                    fileCompiled = ProjectCompiler.prepareForExport(fileCompiled, settings: settings)
                }
            }
            try await export(fileCompiled, settings: settings, range: file.range, to: url)
        }
    }

    /// `--debrief`: the segments, then one file.
    private func exportDebrief(
        _ plan: DebriefPlan, of project: Project, _ compiled: CompiledComposition, settings: ExportSettings,
        to outputURL: URL
    ) async throws {
        if !json {
            print("Debrief:  \(plan.segmentTitles.joined(separator: " · "))  (\(fmt(plan.duration)) s)")
        }
        var lastPrinted = -1
        for try await progress in DebriefExporter.export(
            compiled, project: project, plan: plan, settings: settings, narrated: narrate, to: outputURL)
        {
            if json {
                print(#"{"fraction":\#(progress.fraction),"time":\#(progress.currentTime)}"#)
            } else {
                let percent = Int(progress.fraction * 100)
                if percent / 10 != lastPrinted / 10 {
                    print("  \(percent)%")
                    lastPrinted = percent
                }
            }
        }
        if !json { print("Wrote \(outputURL.path)") }
    }

    /// One file of a batch: a lap or a corner.
    struct BatchFile {
        let title: String
        let range: ClosedRange<Double>
        var retimes: [Retime] = []
    }

    private func export(
        _ compiled: CompiledComposition, settings: ExportSettings, range exportRange: ClosedRange<Double>?,
        to outputURL: URL
    ) async throws {
        let started = Date()
        var lastPrinted = -1
        var frames = 0
        for try await progress in Exporter.export(compiled, settings: settings, range: exportRange, to: outputURL) {
            frames = progress.framesWritten
            if json {
                let line = #"{"fraction":\#(progress.fraction),"frames":\#(progress.framesWritten),"#
                print(line + #""time":\#(progress.currentTime)}"#)
            } else {
                let percent = Int(progress.fraction * 100)
                if percent / 10 != lastPrinted / 10 {
                    print("  \(percent)%  (\(progress.framesWritten) frames)")
                    lastPrinted = percent
                }
            }
        }
        let elapsed = Date().timeIntervalSince(started)
        let fps = elapsed > 0 ? Double(frames) / elapsed : 0
        if !json { print("Done: \(frames) frames in \(fmt(elapsed)) s (\(fmt(fps)) fps) → \(outputURL.path)") }
    }

    /// Loads, optionally templates, and compiles a project; resolves its settings and lap range.
    private struct LoadedForRender {
        var compiled: CompiledComposition
        var settings: ExportSettings
        var range: ClosedRange<Double>?
        /// The files of `--laps each` or `--corners`; empty otherwise.
        var batch: [BatchFile] = []
        /// `--debrief`: the pieces of the one video, and the project they are cut from.
        var debrief: (plan: DebriefPlan, project: Project)?
        /// What was compiled, for a batch file with its own retimes to compile again.
        var loaded: ProjectCompiler.LoadedProject?
    }

}

extension Render {
    private func loadProject(_ path: String, range: ClosedRange<Double>?) async throws -> LoadedForRender {
        // The template goes on before the load, which reads what the objects need: the map
        // backgrounds and the coaching track.
        let location = ProjectLocation(URL(fileURLWithPath: path))
        var project = try location.load()
        if let template {
            let chosen =
                try ProjectTemplate.builtIn.first { $0.name.caseInsensitiveCompare(template) == .orderedSame }
                ?? ProjectTemplate(data: Data(contentsOf: URL(fileURLWithPath: template)))
            chosen.apply(to: &project)
        }
        var loaded = try await ProjectCompiler.load(project, location: location)
        // Lights and steering wheels without a channel take the one this logger offers, and a
        // speedometer still on its preset dial is fitted to the file in the unit it shows (#487).
        loaded.project.bindEmptyChannels(loaded.channelSummaries)
        let app = SpeedUnitSetting(rawValue: UserDefaults.standard.value(for: Preferences.speedUnit)) ?? .automatic
        let (settled, sessions) = (loaded.project, loaded.sessions)
        loaded.project.fitSpeedScales(loaded.channelSummaries) { object in
            RenderPlanner.unitResolver(
                for: object, in: settled, sessions: sessions, appSpeedUnit: app, regionalSpeedUnit: .regional()
            ).speed(object.kind.speedUnit)
        }
        for (id, problem) in loaded.problems {
            let label = loaded.project.input(id)?.label ?? "\(id)"
            FileHandle.standardError.write(Data("warning: \(label): \(problem)\n".utf8))
        }
        noteMapPictures(in: loaded.project)
        let compiled = try await ProjectCompiler.compile(loaded)
        let settings = resolveProjectSettings(loaded.project)
        var exportRange = range
        var batch: [BatchFile] = []
        var debriefPlan: DebriefPlan?
        if debrief {
            guard let plan = DebriefPlan.make(in: loaded, duration: compiled.duration, cornerCount: debriefCorners)
            else { throw ValidationError("No lap could be read for a debrief from the video's data.") }
            debriefPlan = plan
        } else if let corners {
            batch = try cornerBatch(corners, in: loaded, duration: compiled.duration)
        } else if laps == "each" {
            let eachLap = ProjectCompiler.lapExports(
                .eachLap(completeOnly: !includePartialLaps, slowerThanBest: skipSlowerThan.map { $0 / 100 }),
                in: loaded, duration: compiled.duration)
            guard !eachLap.isEmpty else { throw ValidationError("No laps in the video's data match.") }
            batch = eachLap.map { BatchFile(title: $0.title, range: $0.range) }
        } else if let laps {
            let parts = laps.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { throw ValidationError("--laps expects first:last, e.g. 2:4.") }
            guard
                let lapRange = ProjectCompiler.exportRange(
                    .laps(first: parts[0], last: parts[1]), in: loaded, duration: compiled.duration)
            else { throw ValidationError("No laps \(parts[0])–\(parts[1]) in the video's data.") }
            exportRange = lapRange
        }
        if !json {
            let objects = loaded.project.displayObjects.map(\.kind.typeName).joined(separator: ", ")
            let counts = "\(loaded.project.inputs.count) inputs, \(loaded.sessions.count) data sessions"
            print("Video:    \(counts); objects: \(objects)")
        }
        return LoadedForRender(
            compiled: compiled, settings: settings, range: exportRange, batch: batch,
            debrief: debriefPlan.map { ($0, loaded.project) }, loaded: loaded)
    }

    /// One line for a project saved with an Apple Maps picture behind a track map (#919).
    private func noteMapPictures(in project: Project) {
        let pictured = project.trackMapsWithPicture.map(\.label)
        guard !pictured.isEmpty else { return }
        let note =
            "note: \(pictured.joined(separator: ", ")): has an Apple Maps picture behind it, which new Track "
            + "Maps no longer offer; rendered as saved\n"
        FileHandle.standardError.write(Data(note.utf8))
    }

    /// `--corners all|opportunities`, retimed by `--slow-braking` and `--hold-reference` (#360).
    private func cornerBatch(_ corners: String, in loaded: ProjectCompiler.LoadedProject, duration: Double) throws
        -> [BatchFile]
    {
        let onlyOpportunities: Bool
        switch corners {
        case "all": onlyOpportunities = false
        case "opportunities": onlyOpportunities = true
        default: throw ValidationError("--corners must be all or opportunities.")
        }
        let retime =
            slowBraking == nil && holdReference == nil
            ? nil : CornerClipRetime(brakingRate: slowBraking, referenceHoldSeconds: holdReference)
        let list = ProjectCompiler.cornerExportList(
            .eachCorner(onlyOpportunities: onlyOpportunities, retime: retime), in: loaded, duration: duration)
        guard !list.files.isEmpty else {
            throw ValidationError(
                list.outside > 0
                    ? "The lap's corners are outside the video."
                    : "No corners could be read from the video's data.")
        }
        return list.files.map { BatchFile(title: $0.title, range: $0.range, retimes: $0.retimes) }
    }

    /// Project export settings with CLI overrides applied.
    private func resolveProjectSettings(_ project: Project) -> ExportSettings {
        var settings = project.export
        settings.width = width ?? project.settings.outputWidth
        settings.height = height ?? project.settings.outputHeight
        settings.frameRate = fps ?? project.settings.frameRate
        if let codec { settings.codec = codec }
        if let bitrate { settings.videoBitrate = bitrate * 1000 }
        if noAudio { settings.audioBitrate = nil }
        settings.width -= settings.width % 2
        settings.height -= settings.height % 2
        return settings
    }

    /// Combines the preset, explicit overrides and the input's own properties into export settings.
    private func resolveSettings(info: MediaInfo) throws -> ExportSettings {
        var settings = ExportSettings(width: info.width, height: info.height)
        if let preset {
            guard let chosen = ExportSettings.presets[preset.lowercased()] else {
                let names = ExportSettings.presets.keys.sorted().joined(separator: ", ")
                throw ValidationError("Unknown preset '\(preset)'. Use one of: \(names)")
            }
            settings = chosen
        }
        if let width { settings.width = width }
        if let height { settings.height = height }
        settings.frameRate = fps ?? (info.nominalFrameRate > 0 ? info.nominalFrameRate : 30)
        if let codec { settings.codec = codec }
        if let bitrate { settings.videoBitrate = bitrate * 1000 }
        if noAudio { settings.audioBitrate = nil }
        settings.width -= settings.width % 2
        settings.height -= settings.height % 2
        return settings
    }

    static func parseBackground(_ text: String) throws -> ExportBackground {
        let lower = text.lowercased()
        if lower == "video" { return .video }
        if lower == "transparent" { return .transparent }
        if lower.hasPrefix("key:"), let color = RGBAColor(hex: String(text.dropFirst(4))) { return .keyColor(color) }
        throw ValidationError("--background must be video, transparent or key:#RRGGBB.")
    }

    static func parseRange(_ text: String) throws -> ClosedRange<Double> {
        let parts = text.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 2, let start = parts[0], let end = parts[1], end > start, start >= 0 else {
            throw ValidationError("Range must be start:end in seconds with end > start, e.g. 0:3.")
        }
        return start...end
    }

    private func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.2f", value)
    }
}

extension ExportSettings.VideoCodec: ExpressibleByArgument {}
