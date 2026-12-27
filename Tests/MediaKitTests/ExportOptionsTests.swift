import AVFoundation
import Foundation
import Testing

@testable import MediaKit
@testable import ProjectModel
@testable import RenderKit
@testable import TelemetryKit

@Suite("Export options", .serialized, .media)
struct ExportOptionsTests {
    /// A 3 s video with a synthetic data input whose laps are 0.5–1.5 s and 1.5–2.5 s in data
    /// time, offset so data time 0 is project time 0.25.
    func loadedProject() async throws -> ProjectCompiler.LoadedProject {
        let video = Input(
            label: "v", source: MediaReference(path: try MediaFixtures.video.path), kind: .video(VideoInputSettings()))
        var data = Input(label: "d", source: MediaReference(path: "unused.csv"), kind: .data(DataInputSettings()))
        data.sync = SyncSettings(startPositionInInput: 0, offsetInProject: 0.25, playSpeed: 1)
        var project = Project(
            inputs: [video, data],
            displayObjects: [
                DisplayObject(label: "v", inputID: video.id, frame: .full, kind: .video(VideoObjectParams())),
                DisplayObject(
                    label: "shape", inputID: nil, frame: UnitRect(x: 0.6, y: 0.6, width: 0.3, height: 0.3),
                    kind: .shape(ShapeParams(shape: .rectangle, fillColor: .white, strokeWidth: 0))),
            ])
        project.settings.outputWidth = 320
        project.settings.outputHeight = 180
        let location = ProjectLocation(URL(fileURLWithPath: "/tmp/x.onboardproj"))
        var loaded = try await ProjectCompiler.load(project, location: location)
        // The CSV does not exist; substitute a synthetic session as if it had loaded.
        loaded.problems[data.id] = nil
        loaded.sessions[data.id] = TelemetrySession(
            info: SessionInfo(sourceFormat: "test"),
            channels: [Channel(role: .speed, name: "s", unit: .metersPerSecond, times: [0, 3], values: [1, 1])],
            laps: [
                Lap(number: 1, start: 0.5, end: 1.5, isComplete: true),
                Lap(number: 2, start: 1.5, end: 2.5, isComplete: true),
            ])
        return loaded
    }

    @Test func missingFilesAreProblemsNotFailures() async throws {
        let loaded = try await loadedProject()
        // Reload from the same project: the data file is missing, the video is fine.
        let fresh = try await ProjectCompiler.load(loaded.project, location: loaded.location)
        #expect(fresh.problems.count == 1)
        #expect(fresh.problems.values.first?.contains("File not found") == true)
        #expect(fresh.mediaInfo.count == 1)
        // A missing video is skipped; with none left, compile says so.
        var broken = loaded.project
        broken.inputs[0].source = MediaReference(path: "/nowhere/missing.mp4")
        let none = try await ProjectCompiler.load(broken, location: loaded.location)
        #expect(none.problems.count == 2)
        await #expect(throws: ProjectCompiler.LoadError.self) { try await ProjectCompiler.compile(none) }
    }

    @Test func aFolderAsAnInputIsAProblemInWords() async throws {
        let loaded = try await loadedProject()
        let folder = FileManager.default.temporaryDirectory.appending(path: "Day \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var project = loaded.project
        project.inputs[1].source = MediaReference(path: folder.path)
        let fresh = try await ProjectCompiler.load(project, location: loaded.location)
        let problem = try #require(fresh.problems[project.inputs[1].id])
        #expect(problem.contains("is a folder, not a file"))
        #expect(!problem.contains("Error Domain"))
    }

    @Test func lapRangesMapThroughSync() async throws {
        let loaded = try await loadedProject()
        let both = ProjectCompiler.exportRange(.laps(first: 1, last: 2), in: loaded, duration: 3)
        #expect(both?.lowerBound == 0.75 && both?.upperBound == 2.75)
        let second = ProjectCompiler.exportRange(.laps(first: 2, last: 2), in: loaded, duration: 3)
        #expect(second?.lowerBound == 1.75 && second?.upperBound == 2.75)
        #expect(ProjectCompiler.exportRange(.laps(first: 7, last: 9), in: loaded, duration: 3) == nil)
        // Timed another way, they are the first file's with laps still, or nobody's (#934).
        let input = try #require(loaded.lapsInput)
        #expect(loaded.exportedLaps(from: loaded)?.range(from: 1, to: 2) == 1...2)
        var none = loaded
        none.sessions[input.id]?.laps = []
        #expect(none.lapsInput == nil && none.exportedLaps(from: loaded) == nil)
        #expect(ProjectCompiler.exportRange(.span(start: 1, end: 10), in: loaded, duration: 3) == 1...3)
        #expect(ProjectCompiler.exportRange(.whole, in: loaded, duration: 3) == nil)
    }

    @Test func lapRangeExportHasTheLapDuration() async throws {
        let output = MediaFixtures.temporaryOutput("laps")
        defer { try? FileManager.default.removeItem(at: output) }
        let loaded = try await loadedProject()
        let compiled = try await ProjectCompiler.compile(loaded)
        let range = try #require(
            ProjectCompiler.exportRange(.laps(first: 2, last: 2), in: loaded, duration: compiled.duration))
        var settings = ExportSettings(width: 320, height: 180, frameRate: 30, videoBitrate: 1_000_000)
        settings.audioBitrate = nil
        for try await _ in Exporter.export(compiled, settings: settings, range: range, to: output) {}
        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        #expect(abs(duration - 1.0) < 0.07)
    }

    /// A range starting just after a tick of the reader's clock: rounded to the nearest tick, the
    /// first frame was read before the range began, and a video of a lap opened on the lap
    /// before it (#845).
    @Test func theFirstFrameIsNeverBeforeTheRangeStarts() async throws {
        #expect(ExportJob.firstReadTime(1.7499, timescale: 600).seconds >= 1.7499)
        #expect(ExportJob.firstReadTime(1.75, timescale: 600).seconds >= 1.75)
        #expect(ExportJob.firstReadTime(0, timescale: 600) == .zero)

        let output = MediaFixtures.temporaryOutput("first-frame")
        defer { try? FileManager.default.removeItem(at: output) }
        let compiled = try await ProjectCompiler.compile(try await loadedProject())
        var settings = ExportSettings(width: 320, height: 180, frameRate: 30, videoBitrate: 1_000_000)
        settings.audioBitrate = nil
        var first: Double?
        for try await progress in Exporter.export(compiled, settings: settings, range: 1.7499...2.0, to: output) {
            first = first ?? progress.currentTime
        }
        let time = try #require(first)
        #expect(time >= 1.7499 && time < 1.7499 + 1.0 / 30)
    }

    /// A start that is a tick in decimal, or a frame boundary, is that tick: the product with the
    /// timescale can come out a hair high (0.07 × 600 = 42.00000000000001), and rounding that up
    /// started an ordinary export 1/600 s late (#845).
    @Test func aStartOnATickIsThatTick() {
        for (seconds, tick) in [(0.07, 42), (0.14, 84), (0.17, 102), (0.28, 168), (0, 0), (1.75, 1050)] {
            #expect(ExportJob.firstReadTime(seconds, timescale: 600).value == Int64(tick), "\(seconds) s")
        }
        for fps in [24, 25, 30, 50, 60] {
            for frame in 0..<(fps * 120) {
                let start = Double(frame) / Double(fps)
                let time = ExportJob.firstReadTime(start, timescale: 600)
                #expect(time.value == Int64(frame * 600 / fps), "frame \(frame) at \(fps) fps")
            }
        }
        // Just past a tick is the next one, and never before the range.
        #expect(ExportJob.firstReadTime(0.0701, timescale: 600).value == 43)
        #expect(ExportJob.firstReadTime(1.7499, timescale: 600).value == 1050)
        for step in 0..<10_000 {
            let start = Double(step) * 0.000_731
            #expect(ExportJob.firstReadTime(start, timescale: 600).seconds >= start - 1e-9, "\(start) s")
        }
    }

    /// A range that starts on a frame boundary exports as it did before the start was rounded up:
    /// its first frame on the boundary, as many frames, the same end.
    @Test func aRangeOnAFrameBoundaryExportsAsBefore() async throws {
        let output = MediaFixtures.temporaryOutput("boundary")
        defer { try? FileManager.default.removeItem(at: output) }
        let compiled = try await ProjectCompiler.compile(try await loadedProject())
        var settings = ExportSettings(width: 320, height: 180, frameRate: 30, videoBitrate: 1_000_000)
        settings.audioBitrate = nil
        let start = 23.0 / 30
        var times: [Double] = []
        var written = 0
        for try await progress in Exporter.export(compiled, settings: settings, range: start...(start + 1), to: output)
        {
            times.append(progress.currentTime)
            written = max(written, progress.framesWritten)
        }
        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        // As measured with the rounding to the nearest tick it replaced.
        #expect(abs((times.first ?? -1) - start) < 1e-9)
        #expect(written == 30)
        #expect(abs((times.last ?? -1) - (start + 1)) < 1e-9)
        #expect(abs(duration - 1.0) < 1e-6)
    }

    @Test func keyColourExportHasNoVideo() async throws {
        let output = MediaFixtures.temporaryOutput("keyed")
        defer { try? FileManager.default.removeItem(at: output) }
        let loaded = try await loadedProject()
        var settings = ExportSettings.overlayKeyed
        settings.width = 320
        settings.height = 180
        settings.frameRate = 30
        let compiled = ProjectCompiler.prepareForExport(try await ProjectCompiler.compile(loaded), settings: settings)
        #expect(compiled.plan.videoLayers.isEmpty)
        for try await _ in Exporter.export(compiled, settings: settings, range: 0...1, to: output) {}
        let frame = try await MediaFixtures.frame(of: output, at: 0.5)
        let background = PixelBuffers.pixel(in: frame, x: 40, y: 40)
        #expect(Int(background.b) > 200 && Int(background.r) < 40 && Int(background.g) < 40)
        let shape = PixelBuffers.pixel(in: frame, x: 240, y: 135)
        #expect(Int(shape.r) > 200 && Int(shape.g) > 200)
    }

    @Test func transparentProResExportKeepsAlpha() async throws {
        let output = MediaFixtures.temporaryOutput("alpha").deletingPathExtension().appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: output) }
        let loaded = try await loadedProject()
        var settings = ExportSettings.overlayAlpha
        settings.width = 320
        settings.height = 180
        settings.frameRate = 30
        let compiled = ProjectCompiler.prepareForExport(try await ProjectCompiler.compile(loaded), settings: settings)
        for try await _ in Exporter.export(compiled, settings: settings, range: 0...1, to: output) {}
        let asset = AVURLAsset(url: output)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let descriptions = try await track.load(.formatDescriptions)
        let codec = descriptions.first.map { CMFormatDescriptionGetMediaSubType($0) }
        #expect(codec == kCMVideoCodecType_AppleProRes4444)
        // Read a frame with alpha: the empty area is transparent, the shape is opaque.
        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(
            track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(readerOutput)
        reader.startReading()
        var buffer: CVPixelBuffer?
        while let sample = readerOutput.copyNextSampleBuffer() {
            if CMSampleBufferGetPresentationTimeStamp(sample).seconds >= 0.5 {
                buffer = CMSampleBufferGetImageBuffer(sample)
                break
            }
        }
        let frame = try #require(buffer)
        #expect(PixelBuffers.pixel(in: frame, x: 40, y: 40).a < 8)
        #expect(PixelBuffers.pixel(in: frame, x: 240, y: 135).a > 240)
    }
}

@Suite("Spherical metadata", .serialized, .media)
struct SphericalMetadataTests {
    func export(spherical: Bool, name: String) async throws -> URL {
        let output = MediaFixtures.temporaryOutput(name)
        let compiled = try await CompositionBuilder.build(
            videos: [VideoInputSpec(url: try MediaFixtures.video)], overlays: [], outputWidth: 160, outputHeight: 80,
            frameRate: 30)
        var settings = ExportSettings(width: 160, height: 80, frameRate: 30, videoBitrate: 600_000)
        settings.spherical = spherical
        for try await _ in Exporter.export(compiled, settings: settings, to: output) {}
        return output
    }

    @Test func exportWritesTheSphericalBoxAndStaysPlayable() async throws {
        let output = try await export(spherical: true, name: "spherical")
        defer { try? FileManager.default.removeItem(at: output) }
        #expect(try SphericalMetadata.isSpherical(output))
        // Chunk offsets must still point at the samples: the file probes and decodes late frames.
        let info = try await MediaProbe.probe(output)
        #expect(abs(info.duration - 3) < 0.1)
        #expect(info.hasAudio)
        let frame = try await MediaFixtures.frame(of: output, at: 2.5)
        let pixel = PixelBuffers.pixel(in: frame, x: 80, y: 40)
        #expect(pixel.a == 255)
        // Tagging twice is a no-op.
        #expect(try SphericalMetadata.inject(into: output) == false)
        let plain = try await export(spherical: false, name: "plain")
        defer { try? FileManager.default.removeItem(at: plain) }
        #expect(try SphericalMetadata.isSpherical(plain) == false)
    }

    @Test func ffprobeSeesSphericalMappingWhenAvailable() async throws {
        let ffprobe = ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
        guard let ffprobe else { return }
        let output = try await export(spherical: true, name: "spherical-ffprobe")
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffprobe)
        process.arguments = [
            "-v", "error", "-select_streams", "v:0", "-show_entries", "stream_side_data=side_data_type,projection",
            "-of", "csv=p=0", output.path,
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let text = String(bytes: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(
            text.lowercased().contains("spherical") && text.lowercased().contains("equirectangular"),
            "ffprobe reported \(text)")
    }
}

@Suite("Spherical fuzzing", .media)
struct SphericalFuzzTests {
    @Test func mutatedContainersNeverCrashTheReaderOrInjector() throws {
        let seed = try Data(contentsOf: try MediaFixtures.video)
        var state: UInt64 = 5
        func next() -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(state >> 33)
        }
        for iteration in 0..<80 {
            var bytes = [UInt8](seed)
            switch next() % 3 {
            case 0: for _ in 0..<(1 + next() % 40) { bytes[next() % min(bytes.count, 4096)] = UInt8(next() % 256) }
            case 1: bytes = Array(bytes.prefix(next() % bytes.count))
            default:
                let at = next() % min(bytes.count, 4096)
                bytes.insert(contentsOf: (0..<(1 + next() % 64)).map { _ in UInt8(next() % 256) }, at: at)
            }
            let url = FileManager.default.temporaryDirectory.appending(path: "fuzz-spherical-\(iteration).mp4")
            try Data(bytes).write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let started = Date()
            _ = try? SphericalMetadata.isSpherical(url)
            _ = try? SphericalMetadata.inject(into: url)
            #expect(Date().timeIntervalSince(started) < 5, "iteration \(iteration) hung")
        }
    }
}

@Suite("Nothing left beside an export (#248)", .media)
struct ExportLeftoverTests {
    @Test func theNetworkPassCopyIsRemovedAndNothingElse() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let names = [
            "Lap 1.mp4", "Lap 1.mp4.sb-00432293-JSNKdA", "Lap 2.mp4", "Lap 2.mp4.sb-00432293-Zx1", "notes.txt",
        ]
        for name in names { try Data("x".utf8).write(to: folder.appending(path: name)) }
        ExportJob.removeLeftovers(beside: folder.appending(path: "Lap 1.mp4"))
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        // Only this export's copy goes; another export's is its own business.
        #expect(left == ["Lap 1.mp4", "Lap 2.mp4", "Lap 2.mp4.sb-00432293-Zx1", "notes.txt"])
    }
}
