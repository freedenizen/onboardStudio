import AppKit
import Foundation
import MediaKit
import ProjectModel
import TelemetryKit

// MARK: - Clip sequences, arrangement and framing (M15)

extension EditorModel {
    /// A new camera on its own lane, whatever the project already holds.
    func addCamera() {
        let urls = OpenPanels.chooseVideos(
            title: "Add Camera",
            message: "Choose the recording of another camera; it gets its own lane and a picture-in-picture window.")
        guard !urls.isEmpty else { return }
        addVideos(at: urls, asCamera: true)
    }

    /// Appends files to a video input's clip sequence.
    func addClips(to inputID: InputID) {
        let urls = OpenPanels.chooseVideos()
        guard !urls.isEmpty else { return }
        let references = urls.map { VideoClip(source: MediaReference.make(for: $0, relativeTo: fileURL)) }
        updateInput(inputID, name: "Add Files to Clip") { input in
            guard case .video(var settings) = input.kind else { return }
            settings.clips.append(contentsOf: references)
            input.kind = .video(settings)
        }
        statusMessage = "Added \(urls.count) file\(urls.count == 1 ? "" : "s") to the clip."
    }

    /// Appends the camera's following chapter files, if any exist next to the first file.
    func addFollowingChapters(to inputID: InputID) {
        guard let input = project.input(inputID), case .video(let settings) = input.kind else { return }
        let last = settings.clips.last.map { location.resolve($0.source) } ?? location.resolve(input.source)
        let chapters = CameraChapters.following(last)
        guard !chapters.isEmpty else {
            statusMessage = "No further chapters found next to \(last.lastPathComponent)."
            return
        }
        let references = chapters.map { VideoClip(source: MediaReference.make(for: $0, relativeTo: fileURL)) }
        updateInput(inputID, name: "Add Chapters") { input in
            guard case .video(var settings) = input.kind else { return }
            settings.clips.append(contentsOf: references)
            input.kind = .video(settings)
        }
        statusMessage = "Added \(chapters.count) chapter\(chapters.count == 1 ? "" : "s")."
    }

    func removeClip(_ index: Int, from inputID: InputID) {
        updateInput(inputID, name: "Remove File from Clip") { input in
            guard case .video(var settings) = input.kind, settings.clips.indices.contains(index) else { return }
            settings.clips.remove(at: index)
            input.kind = .video(settings)
        }
    }

    /// Moves a clip up (−1) or down (+1) in the sequence. Index 0 is the first clip after the
    /// input's own file; moving it up swaps it with that file.
    func moveClip(_ index: Int, by delta: Int, in inputID: InputID) {
        updateInput(inputID, name: "Reorder Files") { input in
            guard case .video(var settings) = input.kind else { return }
            let target = index + delta
            if index == 0, target < 0 {
                // Swap the primary file with the first clip.
                let first = settings.clips.removeFirst()
                settings.clips.insert(VideoClip(source: input.source), at: 0)
                input.source = first.source
                // Begun by another file, it is not the recording the Logbook lined up (#930).
                settings.logbookClip = nil
            } else if settings.clips.indices.contains(index), settings.clips.indices.contains(target) {
                settings.clips.swapAt(index, target)
            } else {
                return
            }
            input.kind = .video(settings)
        }
    }

    /// Project seconds at which a video input ends (its offset plus its played length).
    func end(of video: Input) -> Double? {
        guard let info = loaded?.mediaInfo[video.id], case .video(let settings) = video.kind else { return nil }
        let start = max(settings.trim.start ?? 0, video.sync.startPositionInInput)
        let stop = min(settings.trim.end ?? info.duration, info.duration)
        return video.sync.offsetInProject + max(0, stop - start) / max(video.sync.playSpeed, 0.001)
    }

    /// The files a recording was split into, in order. Empty unless this input joins several,
    /// so callers can treat "no chapters" as "nothing worth showing".
    func chapters(of inputID: InputID) -> [ChapterSpan] { loaded?.chapters[inputID] ?? [] }

    /// The video input listed before `inputID`, if any.
    func previousVideo(before inputID: InputID) -> Input? {
        let videos = project.videoInputs
        guard let index = videos.firstIndex(where: { $0.id == inputID }), index > 0 else { return nil }
        return videos[index - 1]
    }

    /// Places a video input so it starts exactly when the previous video input ends.
    func chainAfterPreviousVideo(_ inputID: InputID) {
        guard let previous = previousVideo(before: inputID), let end = end(of: previous) else {
            statusMessage = "There is no earlier clip to follow."
            return
        }
        guard !inputsMoving(with: inputID).contains(previous.id) else {
            statusMessage =
                "Both clips follow the Logbook, which says how far apart they are. Stop Following the Logbook, in the "
                + "inspector, to close the gap."
            return
        }
        setOffset(of: inputID, to: end, name: "Chain After Previous Clip")
    }

    func setOffset(of inputID: InputID, to seconds: Double, name: String = "Move Clip") {
        // A clip that follows the Logbook takes its session with it, none of it to before the start (#930).
        let value = (max(leastOffset(of: inputID), seconds) * 1000).rounded() / 1000
        updateInput(inputID, name: name) { $0.sync.offsetInProject = value }
    }

    /// Moves a video input up or down in the input list (which is also the chaining order).
    func moveInput(_ inputID: InputID, by delta: Int) {
        edit("Reorder Inputs") { project in
            guard let index = project.inputs.firstIndex(where: { $0.id == inputID }) else { return }
            let target = index + delta
            guard project.inputs.indices.contains(target) else { return }
            project.inputs.swapAt(index, target)
        }
    }

    func setFraming(_ change: (inout CameraFraming) -> Void, name: String = "Change Frame") {
        edit(name) { change(&$0.settings.framing) }
    }

    /// An export finished: the project remembers it, with no step in Undo, and its document is
    /// marked edited so the record is saved with it (#793).
    func recordExport() {
        guard document.record({ $0.exported = true }) else { return }
        syncFromDocument()
        window.flatMap { NSDocumentController.shared.document(for: $0) }?.updateChangeCount(.changeDone)
    }

    /// Whether the guided checklist has anything left to suggest.
    var gettingStartedSteps: [GettingStartedStep] {
        let hasVideo = !project.videoInputs.isEmpty
        let hasData = !project.dataInputs.isEmpty
        let hasOverlays = project.displayObjects.contains { $0.kind.isOverlay }
        let gopro = project.videoInputs.first.flatMap { loaded?.mediaInfo[$0.id] }
        let withoutData = objectsWithoutData
        var steps = [
            GettingStartedStep(
                title: "Add a clip", done: hasVideo,
                detail: "From a GoPro, dash cam or phone. Chapters of one recording are joined automatically.",
                action: .addVideo),
            GettingStartedStep(
                title: "Add the data", done: hasData,
                detail: gopro?.hasGPMF == true
                    ? "This GoPro clip has GPS inside it; use it, or add a RaceChrono/GPX/CSV log."
                    : "A RaceChrono export, GPX, FIT, CSV or the camera's own log.",
                action: gopro?.hasGPMF == true && !hasData ? .useEmbedded : .addData),
            lineUpStep,
            GettingStartedStep(
                title: "Add gauges", done: hasOverlays,
                detail: "Start from a template, then drag objects around the preview and tune them in the inspector.",
                action: .applyTemplate),
        ]
        // Before the export is suggested: a gauge with nothing to draw is in the video as it
        // stands, and only its own inspector said so (#658).
        if !withoutData.isEmpty {
            let gPlotsWithRawAxes = withoutData.contains { object in
                guard case .gForce = object.kind, let id = object.inputID, let session = sessions[id] else {
                    return false
                }
                return UnnamedChannels.hasOnlyRawAxes(session)
            }
            let onlyGPlots = withoutData.allSatisfy { if case .gForce = $0.kind { true } else { false } }
            steps.append(
                GettingStartedStep(
                    title: ObjectsWithoutDataWording.title(withoutData.count), done: false,
                    detail: ObjectsWithoutDataWording.detail(
                        withoutData.map(\.label), unnamedChannels: unnamedChannelsBehindObjectsWithoutData,
                        rawAxes: gPlotsWithRawAxes, onlyGPlots: onlyGPlots),
                    action: .mapAttributes))
        }
        // A G plot with one axis mapped draws, but not the car: the step stays until the other
        // axis is mapped too (#817).
        let missingPart = objectsMissingPartOfTheirData
        if !missingPart.isEmpty {
            steps.append(
                GettingStartedStep(
                    title: ObjectsWithoutDataWording.partTitle(missingPart.count), done: false,
                    detail: ObjectsWithoutDataWording.partDetail(
                        missingPart.map(\.object.label), missing: missingPart.flatMap(\.missing)),
                    action: .completeAttributes))
        }
        // A gauge bound to the wrong column draws, pinned at one end of its scale, and nothing
        // said so: the v0.39.0 review exported a tachometer reading a brake pressure (#789).
        let offScale = objectsOffScale
        if !offScale.isEmpty {
            steps.append(
                GettingStartedStep(
                    title: OffScaleWording.title(offScale.count), done: false,
                    detail: OffScaleWording.detail(
                        offScale.map(\.label),
                        atLowest: offScale.filter { self.offScale($0)?.excursion.isPastAnEnd() == false }.count),
                    action: .checkScales))
        }
        steps.append(
            GettingStartedStep(
                title: "Export", done: hasExported, detail: "Render the video, then upload it to YouTube.",
                action: .export))
        return steps
    }

    /// The objects on show whose data file has none of the channels they draw.
    var objectsWithoutData: [DisplayObject] { project.objectsWithoutData(loaded?.channelSummaries ?? [:]) }

    /// The G plots on show that draw one axis and lack the other (#817), with what they lack.
    var objectsMissingPartOfTheirData: [(object: DisplayObject, missing: [String])] {
        project.objectsMissingPartOfTheirData(loaded?.channelSummaries ?? [:])
    }

    /// The channels those objects wait for, with who is waiting (#755): what the attribute window
    /// lists whatever else it shows. `input` narrows it to one data file's objects.
    func channelsWaitingForData(input: InputID? = nil) -> [WaitingChannel] {
        project.channelsWaitingForData(loaded?.channelSummaries ?? [:], input: input)
    }

    /// How many channels the data files of the objects without data know only by the logger's
    /// number: when there are any, that is why the objects draw nothing, and the next step says so
    /// rather than that the file has no such channel (#755).
    var unnamedChannelsBehindObjectsWithoutData: Int {
        let inputs = Set(objectsWithoutData.compactMap(\.inputID))
        return inputs.reduce(0) { total, id in total + (sessions[id].map(UnnamedChannels.count(in:)) ?? 0) }
    }

    /// Takes them out of the project: one step of Undo.
    func removeObjectsWithoutData() {
        let ids = Set(objectsWithoutData.map(\.id))
        guard !ids.isEmpty else { return }
        if let selected = selectedObjectID, ids.contains(selected) { selectedObjectID = nil }
        edit(ids.count == 1 ? "Remove Gauge Without Data" : "Remove Gauges Without Data") { project in
            project.displayObjects.removeAll { ids.contains($0.id) }
        }
    }
}

struct GettingStartedStep: Identifiable {
    enum Action {
        case addVideo, addData, useEmbedded, sync, lineUpInLogbook, applyTemplate
        case mapAttributes, completeAttributes, checkScales, export
    }

    let title: String
    let done: Bool
    let detail: String
    let action: Action
    var id: String { title }
}

// MARK: - Timeline view state, snapping and trimming

extension EditorModel {
    /// The span the timeline draws: the project, or further if a video has been dragged past it.
    var timelineDuration: Double {
        max(duration, project.videoInputs.compactMap { end(of: $0) }.max() ?? 0, 0.001)
    }

    /// Targets the magnet snaps to: zero, the playhead and every other video's start and end.
    func snapTargets(excluding inputID: InputID? = nil) -> [Double] {
        var targets: [Double] = [0, currentTime]
        let moving = inputID.map(inputsMoving(with:)) ?? []
        for video in project.videoInputs where !moving.contains(video.id) {
            targets.append(video.sync.offsetInProject)
            if let end = end(of: video) { targets.append(end) }
        }
        return targets
    }

    private var snapTolerance: Double { timelineDuration * 0.015 / timelineZoom }

    func snapped(_ time: Double, excluding inputID: InputID? = nil) -> Double {
        guard snappingEnabled else { return time }
        return TimelineSnapping(targets: snapTargets(excluding: inputID), tolerance: snapTolerance).snap(time)
    }

    func snappedSpan(start: Double, length: Double, excluding inputID: InputID? = nil) -> Double {
        guard snappingEnabled else { return start }
        return TimelineSnapping(targets: snapTargets(excluding: inputID), tolerance: snapTolerance)
            .snapSpan(start: start, length: length)
    }

    /// Moves the head of a video to project time `time`, keeping the picture where it was.
    func trimHead(of inputID: InputID, toProjectTime time: Double) {
        guard let video = project.input(inputID), case .video = video.kind else { return }
        let sync =
            video.logbookClip == nil
            ? VideoTrimming.headTrimmed(video.sync, toProjectTime: time) : video.headTrimmedInStep(toProjectTime: time)
        updateInput(inputID, name: "Trim Clip Start") { $0.sync = sync }
    }

    /// Ends a video at project time `time` by setting its trim end (in file seconds).
    func trimTail(of inputID: InputID, toProjectTime time: Double) {
        guard let video = project.input(inputID), case .video(let settings) = video.kind else { return }
        let end = VideoTrimming.tailTrimmed(
            video.sync, trim: settings.trim, toProjectTime: time, fullDuration: loaded?.mediaInfo[inputID]?.duration)
        updateInput(inputID, name: "Trim Clip End") { input in
            guard case .video(var s) = input.kind else { return }
            s.trim.end = end
            input.kind = .video(s)
        }
    }

    func zoomTimeline(by factor: Double) {
        timelineZoom = min(max(timelineZoom * factor, 1), 64)
    }

    func fitTimeline() { timelineZoom = 1 }
}

extension EditorModel {
    /// Edits one clip of a sequence (trim or gap).
    func updateClip(_ index: Int, in inputID: InputID, name: String, _ change: (inout VideoClip) -> Void) {
        updateInput(inputID, name: name) { input in
            guard case .video(var settings) = input.kind, settings.clips.indices.contains(index) else { return }
            change(&settings.clips[index])
            input.kind = .video(settings)
        }
    }
}

// MARK: - Viewer panning

extension EditorModel {
    /// Live update while dragging the picture (no undo entry per mouse move).
    func previewFraming(centerX: Double, centerY: Double) {
        var framing = project.settings.framing
        framing.centerX = min(max(centerX, 0), 1)
        framing.centerY = min(max(centerY, 0), 1)
        setFramingLive(framing)
    }

    /// One undoable step for the whole drag, registered against where it started.
    func commitFraming(centerX: Double, centerY: Double, from original: CGPoint) {
        var before = project.settings.framing
        before.centerX = original.x
        before.centerY = original.y
        var after = before
        after.centerX = min(max(centerX, 0), 1)
        after.centerY = min(max(centerY, 0), 1)
        setFramingLive(before)
        setFraming({ $0 = after }, name: "Move Frame")
    }
}

extension EditorModel {
    /// Applies a framing without an undo entry (used while a drag is in progress).
    func setFramingLive(_ framing: CameraFraming) {
        document.apply(nil, name: "") { $0.settings.framing = framing }
        syncFromDocument()
    }
}

// MARK: - Trim to the playhead (#54)

extension EditorModel {
    /// Whether there is a video selected that trim-to-playhead could act on.
    var canTrimToPlayhead: Bool { selectedTrimmableVideo != nil }

    private var selectedTrimmableVideo: Input? {
        guard selectedObjectID == nil, selectedMarkerID == nil, let input = selectedInput,
            input.kind.isVideo || input.kind.isData
        else { return nil }
        return input
    }

    /// Where a trimmable input starts and ends on the project ruler. Video length comes from the
    /// file, a data session's from its own time range, so the two are asked separately.
    private func trimmableSpan(of input: Input) -> (start: Double, end: Double)? {
        if input.kind.isVideo {
            guard let end = end(of: input) else { return nil }
            return (input.sync.offsetInProject, end)
        }
        let span = dataSpan(of: input)
        return span.end > span.start ? span : nil
    }

    /// Trims a data input by moving its own trim, in the file's seconds.
    private func trimData(_ input: Input, toProjectTime time: Double, head: Bool) {
        let fileTime = input.sync.inputTime(forProjectTime: time)
        updateInput(input.id, name: head ? "Trim Data Start" : "Trim Data End") { updated in
            guard case .data(var settings) = updated.kind else { return }
            if head {
                settings.trim.start = fileTime
                // The picture and the data must still line up afterwards, so the input slides
                // along the timeline by as much as was dropped off its front.
                updated.sync.offsetInProject = time
                updated.sync.startPositionInInput = fileTime
            } else {
                settings.trim.end = fileTime
            }
            updated.kind = .data(settings)
        }
    }

    /// Drops everything before the playhead, as Resolve's Trim Start does.
    ///
    /// There is no separate "trim to marker": jump to the marker with ⇧↑/⇧↓, which puts the
    /// playhead on it, then trim — the same two steps Resolve uses, and one command rather than
    /// two that can disagree.
    func trimStartToPlayhead() {
        guard let input = selectedTrimmableVideo else {
            statusMessage = "Select a clip or data file on the timeline to trim it."
            return
        }
        let time = currentTime
        guard let span = trimmableSpan(of: input), time > span.start, time < span.end else {
            statusMessage = "Put the playhead inside \(input.label) to trim it."
            return
        }
        if input.kind.isVideo {
            trimHead(of: input.id, toProjectTime: time)
        } else {
            trimData(input, toProjectTime: time, head: true)
        }
        statusMessage = "Trimmed the start of \(input.label) to the playhead."
    }

    /// Drops everything after the playhead, as Resolve's Trim End does.
    func trimEndToPlayhead() {
        guard let input = selectedTrimmableVideo else {
            statusMessage = "Select a clip or data file on the timeline to trim it."
            return
        }
        let time = currentTime
        guard let span = trimmableSpan(of: input), time > span.start, time < span.end else {
            statusMessage = "Put the playhead inside \(input.label) to trim it."
            return
        }
        if input.kind.isVideo {
            trimTail(of: input.id, toProjectTime: time)
        } else {
            trimData(input, toProjectTime: time, head: false)
        }
        statusMessage = "Trimmed the end of \(input.label) to the playhead."
    }
}
