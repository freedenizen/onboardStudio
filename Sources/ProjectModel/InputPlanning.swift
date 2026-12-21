import Foundation
import UniformTypeIdentifiers

/// Where a video file added to a project should go.
public enum VideoAddition: Equatable, Sendable {
    /// The file is already the source or a clip of `inputID`.
    case alreadyPresent(URL, in: InputID)
    /// Play the files after the last clip of the project's only camera lane.
    case appendClips(to: InputID, [URL])
    /// A new video input (a new lane), the first file plus its chapters as clips.
    case newInput([URL])
}

/// Decides how added files fit an existing project: chapters join their recording, a file already
/// in the project is not added twice, and every distinct recording gets its own lane so it can be
/// moved, trimmed and relabelled on its own. "Add Camera" is the same, except the new lane is
/// meant to play *alongside* the others rather than after them.
public enum InputPlanning {
    public static func plan(
        adding urls: [URL], to project: Project, asCamera: Bool = false, resolve: (MediaReference) -> URL
    ) -> [VideoAddition] {
        let present = presentFiles(in: project, resolve: resolve)
        var actions: [VideoAddition] = []
        for group in CameraChapters.group(urls) {
            var fresh: [URL] = []
            for url in group {
                if let owner = present[url.standardizedFileURL.path] {
                    actions.append(.alreadyPresent(url, in: owner))
                } else {
                    fresh.append(url)
                }
            }
            guard !fresh.isEmpty else { continue }
            // Later chapters of a recording already in the project join it; anything else is a
            // recording in its own right and opens its own lane.
            if !asCamera, let lane = continuedRecording(startingWith: fresh[0], present: present) {
                actions.append(.appendClips(to: lane, fresh))
            } else {
                actions.append(.newInput(fresh))
            }
        }
        return actions
    }

    /// The input holding the chapter that comes immediately before `url`, when there is one — i.e.
    /// `url` continues a recording the project already plays.
    static func continuedRecording(startingWith url: URL, present: [String: InputID]) -> InputID? {
        guard let previous = CameraChapters.previousChapter(of: url) else { return nil }
        return present[previous.standardizedFileURL.path]
    }
}

extension InputPlanning {
    /// Every video file the project already plays, by standardised path, with the lane it is on.
    static func presentFiles(in project: Project, resolve: (MediaReference) -> URL) -> [String: InputID] {
        var present: [String: InputID] = [:]
        for input in project.videoInputs {
            present[resolve(input.source).standardizedFileURL.path] = input.id
            if case .video(let settings) = input.kind {
                for clip in settings.clips { present[resolve(clip.source).standardizedFileURL.path] = input.id }
            }
        }
        return present
    }
}

extension InputPlanning {
    /// The data input whose file is `url`, when the project has it already (#892): a data file is
    /// not added twice, as a video is not.
    public static func dataInput(
        holding url: URL, in project: Project, resolve: (MediaReference) -> URL
    ) -> InputID? {
        let path = url.standardizedFileURL.path
        return project.dataInputs.first { resolve($0.source).standardizedFileURL.path == path }?.id
    }

    /// What the status line says of a data file the project has already (#892): "The project already
    /// has Sonoma.csv, as “Sonoma”; nothing was added."
    public static func alreadyHas(_ url: URL, as label: String?) -> String {
        let name = url.lastPathComponent
        guard let label, !label.isEmpty, label != url.deletingPathExtension().lastPathComponent else {
            return "The project already has \(name); nothing was added."
        }
        return "The project already has \(name), as “\(label)”; nothing was added."
    }
}

extension Project {
    /// Binds objects whose input is missing: data objects to the first data input, video objects
    /// to the video inputs in order (each input to at most one unbound object). Templates leave
    /// their objects unbound until the inputs arrive, and removed inputs leave orphans behind.
    public mutating func bindOrphanObjects() {
        let videoIDs = videoInputs.map(\.id)
        let dataID = dataInputs.first?.id
        var taken = Set<InputID>()
        for object in displayObjects {
            if case .video = object.kind, let id = object.inputID, videoIDs.contains(id) { taken.insert(id) }
        }
        for index in displayObjects.indices {
            let object = displayObjects[index]
            if case .video = object.kind {
                if let id = object.inputID, videoIDs.contains(id) { continue }
                guard let free = videoIDs.first(where: { !taken.contains($0) }) else { continue }
                displayObjects[index].inputID = free
                taken.insert(free)
            } else if object.kind.needsData {
                if let id = object.inputID, input(id)?.kind.isData == true { continue }
                displayObjects[index].inputID = dataID
            }
        }
    }
}

extension Project {
    /// The data input an object reads: its own, except that an image object takes its picture
    /// from an image input and its data from the first data input.
    public func dataInputID(for object: DisplayObject) -> InputID? {
        object.kind.needsImage ? dataInputs.first?.id : object.inputID
    }

    /// Moves objects naming a channel by what an earlier build called it to the name it has now
    /// (#921): a template, a style or a copied object made when a RaceChrono archive's RPM was
    /// `canbus:10024`. Nothing in a project saved then, whose data is still read under those names.
    /// Returns the labels of the objects it moved.
    @discardableResult
    public mutating func followRenamedChannels(_ channels: [InputID: [ChannelSummary]]) -> [String] {
        var moved: [String] = []
        for index in displayObjects.indices {
            let object = displayObjects[index]
            guard let inputID = dataInputID(for: object), let available = channels[inputID] else { continue }
            let offered = Set(available.map(\.identifier))
            var names: [String: String] = [:]
            for channel in available {
                for earlier in channel.earlierIdentifiers where !offered.contains(earlier) {
                    names[earlier] = channel.identifier
                }
            }
            guard !names.isEmpty else { continue }
            displayObjects[index].kind.renameChannels { names[$0] ?? $0 }
            if displayObjects[index].kind != object.kind { moved.append(object.label) }
        }
        return moved
    }

    /// Gives lights and steering wheels that have no channel yet the one their data input offers
    /// (templates and object presets name none, because every logger names them differently).
    /// Returns the labels of the objects it bound.
    @discardableResult
    public mutating func bindEmptyChannels(_ channels: [InputID: [ChannelSummary]]) -> [String] {
        // First, so an object that named its channel keeps it rather than being given another.
        var bound = followRenamedChannels(channels)
        for index in displayObjects.indices {
            let object = displayObjects[index]
            guard let inputID = object.inputID, let available = channels[inputID], !available.isEmpty else { continue }
            switch object.kind {
            case .indicator(let params) where params.channel.isEmpty:
                let adapted = params.adapted(to: available)
                guard !adapted.channel.isEmpty else { continue }
                displayObjects[index].kind = .indicator(adapted)
                bound.append(object.label)
            case .steeringWheel(let params) where params.channel.isEmpty:
                let adapted = params.adapted(to: available)
                guard !adapted.channel.isEmpty else { continue }
                displayObjects[index].kind = .steeringWheel(adapted)
                bound.append(object.label)
            case .gForce(let params):
                let adapted = params.adapted(to: available)
                guard adapted != params else { continue }
                displayObjects[index].kind = .gForce(adapted)
                bound.append(object.label)
            default:
                continue
            }
        }
        return bound
    }
}

extension Project {
    /// Fits the dial of every speedometer that still has its preset scale to the data it now has
    /// (#487), in the unit `unit` says the object is drawn in. A template is laid out before any
    /// file is loaded, with a dial of 0–160; left at that, a car shown in km/h pegged the needle
    /// at 99 mph on every straight. A dial whose scale somebody changed is theirs and is left
    /// alone, and so is every dial in a project saved before this — neither waits for data.
    /// Returns the labels of the objects it fitted.
    @discardableResult
    public mutating func fitSpeedScales(
        _ channels: [InputID: [ChannelSummary]], unit: (DisplayObject) -> SpeedDisplayUnit
    ) -> [String] {
        let preset = GaugeParams.speedometer()
        var fitted: [String] = []
        for index in displayObjects.indices {
            let object = displayObjects[index]
            guard let params = object.kind.gaugeParams, params.scaleAwaitsData else { continue }
            guard let inputID = object.inputID, let available = channels[inputID], !available.isEmpty else { continue }
            var changed = params
            let untouched =
                (params.minValue, params.maxValue, params.majorTick, params.minorTick)
                == (preset.minValue, preset.maxValue, preset.majorTick, preset.minorTick)
            if untouched { changed = params.fitted(to: available, speedUnit: unit(object)) }
            // Fitted, or changed by hand: either way it no longer waits.
            changed.scaleAwaitsData = false
            // Numbers typed before the file came are in the unit the dial is drawn in now (#699).
            if !untouched, ChannelSummary.isSpeed(changed.channel) { changed.scaleUnit = unit(object) }
            displayObjects[index].kind = object.kind.replacingGaugeParams(changed)
            if untouched, changed.maxValue != params.maxValue || changed.majorTick != params.majorTick {
                fitted.append(object.label)
            }
        }
        return fitted
    }
}

extension Project {
    /// Removes an input and keeps every object that used it (#213).
    ///
    /// Removing a data file used to delete the gauges, maps and timers bound to it, so replacing a
    /// log with a better one meant building the overlay again. The objects are the user's work and
    /// the file is only what they read: they stay, unbound, and are rebound at once to another
    /// input of the same kind when the project has one — or to the next one added, which is what
    /// `bindOrphanObjects` already does for a template's objects.
    public mutating func removeInput(_ id: InputID) {
        inputs.removeAll { $0.id == id }
        for index in displayObjects.indices where displayObjects[index].inputID == id {
            displayObjects[index].inputID = nil
        }
        bindOrphanObjects()
    }
}

/// What a set of dropped files is to a project.
public struct DroppedFiles: Equatable, Sendable {
    public var videos: [URL] = []
    public var images: [URL] = []
    public var data: [URL] = []
    /// Folders, project packages among them: a project takes files, so these are none of the above.
    public var folders: [URL] = []

    public init(videos: [URL] = [], images: [URL] = [], data: [URL] = [], folders: [URL] = []) {
        self.videos = videos
        self.images = images
        self.data = data
        self.folders = folders
    }
}

extension InputPlanning {
    /// Sorts dropped files by what a project does with each: videos, images, and everything else
    /// as a data log. A folder is set aside instead of being read as a log, which could only fail
    /// (#466) — the Logbook is what takes a day's folder.
    public static func sort(dropped urls: [URL], isFolder: (URL) -> Bool = InputPlanning.isFolder) -> DroppedFiles {
        var files = DroppedFiles()
        for url in urls {
            let type = UTType(filenameExtension: url.pathExtension) ?? .data
            if isFolder(url) {
                files.folders.append(url)
            } else if type.conforms(to: .movie) || type.conforms(to: .video)
                || videoExtensions.contains(url.pathExtension.lowercased())
            {
                files.videos.append(url)
            } else if type.conforms(to: .image) {
                files.images.append(url)
            } else {
                files.data.append(url)
            }
        }
        return files
    }

    /// Extensions that are video whatever the system says of them.
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mts", "m2ts", "avi", "mkv", "360"]

    /// Whether `url` is a directory on disk, a file package included.
    public static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
