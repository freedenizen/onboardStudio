import Foundation

/// Display objects on the pasteboard (#893): what Edit ▸ Copy and Cut put there and Paste adds to
/// a project, and what Duplicate copies without the pasteboard.
///
/// Everything about how each object draws goes with it. The video picture does not: it is the
/// camera's place in the frame, one to an input, and copying it would make a second picture of
/// the same video, which nothing else in the app makes. The image files the objects show go too,
/// by where they are on disk, so a paste into another project can find them there.
public struct CopiedObjects: Hashable, Codable, Sendable {
    public static let formatVersion = 1
    public static let pasteboardType = "com.freedenizen.onboardstudio.objects"

    public var formatVersion: Int
    /// The schema of the project the objects were copied from. A newer one may carry what this
    /// build would drop, so it is refused rather than pasted in part.
    public var schemaVersion: Int
    /// The editor they were copied from, for as long as it is open: a paste into it keeps the
    /// objects' data and segments as they were; a paste anywhere else binds them as a template's.
    public var source: UUID
    /// In draw order, the back first.
    public var objects: [DisplayObject]
    /// What each segment of the source's timeline changes about them.
    public var segments: [CopiedSegment]
    /// The image inputs the objects show, each with its file's full path.
    public var images: [Input]

    public struct CopiedSegment: Hashable, Codable, Sendable {
        public var id: SegmentID
        public var overrides: [CopiedOverride]
    }

    public struct CopiedOverride: Hashable, Codable, Sendable {
        public var object: DisplayObjectID
        public var override: ObjectOverride
    }

    /// The objects of `ids` that can be copied from `project`, by `source`. `resolve` gives an
    /// image's file where the source project finds it. Empty `objects` when none of them can be.
    public init(
        _ ids: Set<DisplayObjectID>, from project: Project, source: UUID, resolve: (MediaReference) -> URL
    ) {
        formatVersion = Self.formatVersion
        schemaVersion = Project.currentSchemaVersion
        self.source = source
        objects = project.displayObjects.filter { ids.contains($0.id) && $0.kind.isOverlay }
        let copied = Set(objects.map(\.id))
        segments = project.timeline.segments.compactMap { segment in
            let overrides = segment.overrides.filter { copied.contains($0.key) }
                .map { CopiedOverride(object: $0.key, override: $0.value) }
                .sorted { $0.object.rawValue.uuidString < $1.object.rawValue.uuidString }
            return overrides.isEmpty ? nil : CopiedSegment(id: segment.id, overrides: overrides)
        }
        var images: [Input] = []
        for object in objects where object.kind.needsImage {
            guard let id = object.inputID, !images.contains(where: { $0.id == id }), var input = project.input(id),
                input.kind.isImage
            else { continue }
            input.source = MediaReference(path: resolve(input.source).standardizedFileURL.path)
            images.append(input)
        }
        self.images = images
    }

    /// Whether any of `ids` in `project` can be copied: everything but the video picture.
    public static func canCopy(_ ids: Set<DisplayObjectID>, from project: Project) -> Bool {
        project.displayObjects.contains { ids.contains($0.id) && $0.kind.isOverlay }
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// The objects in `data`, or `nil` for anything this build cannot paste whole: not objects at
    /// all, or copied by a newer build. A refusal is quiet — Paste stays dimmed.
    public init?(data: Data) {
        guard let decoded = try? JSONDecoder().decode(CopiedObjects.self, from: data),
            decoded.formatVersion <= Self.formatVersion, decoded.schemaVersion <= Project.currentSchemaVersion,
            !decoded.objects.isEmpty
        else { return nil }
        self = decoded
    }
}

/// Where copied objects are pasted, beyond the project itself: what the app knows that the
/// document does not.
public struct PasteDestination {
    /// The editor pasted into; the same as the copy's `source` when it is the project they came from.
    public var editor: UUID
    /// What each data input offers, once read.
    public var channels: [InputID: [ChannelSummary]]
    /// The project's file, which a new image input's path is written relative to, as Add Image…
    /// writes it; `nil` before it is saved.
    public var fileURL: URL?
    /// Where the project finds a file.
    public var resolve: (MediaReference) -> URL
    /// The unit a speed is drawn in, for a bar's scale fitted afresh.
    public var speedUnit: (DisplayObject) -> SpeedDisplayUnit

    public init(
        editor: UUID, channels: [InputID: [ChannelSummary]] = [:], fileURL: URL? = nil,
        resolve: @escaping (MediaReference) -> URL = { $0.resolved(relativeTo: nil) },
        speedUnit: @escaping (DisplayObject) -> SpeedDisplayUnit = { _ in .mph }
    ) {
        self.editor = editor
        self.channels = channels
        self.fileURL = fileURL
        self.resolve = resolve
        self.speedUnit = speedUnit
    }
}

extension Project {
    /// How far a pasted object steps down and right from one already at its place, as a fraction of
    /// the frame: enough to see both, as Keynote's paste does.
    public static let pasteStep = 0.02

    /// Adds `copied` on top of the stack and returns the new objects' ids (#893).
    ///
    /// Each is the copy's object with a fresh id, unlocked, its label as it was. It keeps its place
    /// unless an object of this project is already exactly there, and then steps down and right
    /// until none is — so a second paste cascades — staying inside the frame; several move
    /// together, keeping their arrangement. Members of one group copied together make one new
    /// group; a lone member comes ungrouped.
    ///
    /// Into the project it came from, each keeps its data and the segments' changes to it. Into
    /// another, it is bound as a template's object is: to this project's inputs
    /// (`bindOrphanObjects`), with a channel this project's data has not got given up for the one
    /// it offers (`adapted(to:)`, `bindEmptyChannels`); the segments are not these, and their
    /// changes are dropped. An image comes with its file, as Add Image… would add it here.
    @discardableResult
    public mutating func paste(_ copied: CopiedObjects, into destination: PasteDestination) -> [DisplayObjectID] {
        let sameProject = copied.source == destination.editor
        var newIDs: [DisplayObjectID: DisplayObjectID] = [:]
        let groupCounts = Dictionary(grouping: copied.objects.compactMap(\.groupID), by: { $0 }).mapValues(\.count)
        var newGroups: [ObjectGroupID: ObjectGroupID] = [:]
        let (dx, dy) = pasteOffset(for: copied.objects.map(\.frame))
        var pasted: [DisplayObject] = []
        for original in copied.objects {
            var object = original
            object.id = DisplayObjectID()
            newIDs[original.id] = object.id
            object.isLocked = false
            object.frame = original.frame.offset(dx, dy)
            object.groupID = original.groupID.flatMap { group in
                guard groupCounts[group, default: 0] > 1 else { return nil }
                if let mapped = newGroups[group] { return mapped }
                let mapped = ObjectGroupID()
                newGroups[group] = mapped
                return mapped
            }
            if object.kind.needsImage { object.inputID = imageInput(for: original.inputID, in: copied, destination) }
            pasted.append(object)
        }
        // The rules a template's objects are bound by, applied to these alone: the rest of the
        // project is not this paste's to change. An input this project has not got is replaced by
        // its own, as an object left by a removed input is.
        var scratch = Project(inputs: inputs, displayObjects: pasted)
        scratch.bindOrphanObjects()
        if !sameProject {
            scratch.followRenamedChannels(destination.channels)
            for index in scratch.displayObjects.indices {
                forgetMissing(in: &scratch.displayObjects[index], destination)
            }
            scratch.bindEmptyChannels(destination.channels)
        }
        displayObjects += scratch.displayObjects
        if sameProject {
            for segment in copied.segments {
                guard let index = timeline.segments.firstIndex(where: { $0.id == segment.id }) else { continue }
                for item in segment.overrides {
                    guard let id = newIDs[item.object] else { continue }
                    var override = item.override
                    override.frame = override.frame?.offset(dx, dy)
                    timeline.segments[index].overrides[id] = override
                }
            }
        }
        return pasted.map(\.id)
    }

    /// How far to move frames pasted here: nowhere when none of them sits exactly on an object of
    /// this project, else `pasteStep` down and right until none does, kept inside the frame.
    func pasteOffset(for frames: [UnitRect]) -> (Double, Double) {
        let taken = displayObjects.filter(\.kind.isOverlay).map(\.frame)
        func clash(_ dx: Double, _ dy: Double) -> Bool {
            frames.contains { frame in taken.contains { $0.isSame(as: frame.offset(dx, dy)) } }
        }
        // As far as the frames can go before one leaves the picture; one already outside stays.
        let roomRight = max(0, frames.map { 1 - ($0.x + $0.width) }.min() ?? 0)
        let roomDown = max(0, frames.map { 1 - ($0.y + $0.height) }.min() ?? 0)
        var step = 0
        var offset = (0.0, 0.0)
        while clash(offset.0, offset.1) {
            step += 1
            let next = (min(Double(step) * Self.pasteStep, roomRight), min(Double(step) * Self.pasteStep, roomDown))
            // In the corner with nowhere further to go: it stays there, on top.
            guard next != offset else { break }
            offset = next
        }
        return offset
    }

    /// The image input a pasted image object shows: its own when this project has it, else one
    /// of this project's for the same file, else that file added here as Add Image… adds one.
    private mutating func imageInput(
        for id: InputID?, in copied: CopiedObjects, _ destination: PasteDestination
    ) -> InputID? {
        guard let id else { return nil }
        if input(id)?.kind.isImage == true { return id }
        guard var image = copied.images.first(where: { $0.id == id }) else { return nil }
        let url = URL(fileURLWithPath: image.source.path).standardizedFileURL
        if let existing = inputs.first(where: {
            $0.kind.isImage && destination.resolve($0.source).standardizedFileURL.path == url.path
        }) {
            return existing.id
        }
        image.id = InputID()
        image.source = MediaReference.make(for: url, relativeTo: destination.fileURL)
        inputs.append(image)
        return image.id
    }

    /// Gives up the channels and the second map input `object` names of another project that this
    /// one has not got, for `bindEmptyChannels` to fill as it fills a template's objects. A gauge,
    /// a readout or a graph keeps its channel, as a template's does, and its inspector says when
    /// the data has none of that name.
    private func forgetMissing(in object: inout DisplayObject, _ destination: PasteDestination) {
        if case .trackMap(var params) = object.kind, let second = params.secondInputID, input(second) == nil {
            params.secondInputID = nil
            object.kind = .trackMap(params)
        }
        guard let id = object.inputID, let offered = destination.channels[id], !offered.isEmpty else { return }
        let names = Set(offered.map(\.identifier))
        func missing(_ channel: String) -> Bool { !channel.isEmpty && !names.contains(channel) }
        switch object.kind {
        case .indicator(var params) where missing(params.channel):
            params.channel = ""
            object.kind = .indicator(params)
        case .steeringWheel(var params) where missing(params.channel):
            params.channel = ""
            object.kind = .steeringWheel(params)
        case .gForce(var params):
            // An axis left empty reads the standard role, which `adapted(to:)` then checks.
            if missing(params.lateralChannel) { params.lateralChannel = "" }
            if missing(params.longitudinalChannel) { params.longitudinalChannel = "" }
            object.kind = .gForce(params)
        case .bar(let params) where missing(params.channel):
            // On this data's channel for the same thing, and its scale fitted to it, as Add Object
            // makes one (#706); a scale for another channel would mislead.
            let adapted = params.adapted(to: offered)
            guard adapted.channel != params.channel else { break }
            object.kind = .bar(adapted.fitted(to: offered, speedUnit: destination.speedUnit(object)))
        default:
            break
        }
    }
}

extension Project {
    /// Which of `ids` Delete and Cut take (#90, #893): those that are not locked.
    public func removableObjects(_ ids: Set<DisplayObjectID>) -> Set<DisplayObjectID> {
        ids.filter { displayObject($0)?.isLocked == false }
    }
}

extension UnitRect {
    func offset(_ dx: Double, _ dy: Double) -> UnitRect {
        UnitRect(x: x + dx, y: y + dy, width: width, height: height)
    }

    /// The same place, give or take the rounding of a sum.
    func isSame(as other: UnitRect) -> Bool {
        let epsilon = 1e-9
        return abs(x - other.x) < epsilon && abs(y - other.y) < epsilon && abs(width - other.width) < epsilon
            && abs(height - other.height) < epsilon
    }
}
