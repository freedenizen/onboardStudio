import Foundation
import Importers
import MediaKit
import ProjectModel

// MARK: - Adding files: chapters, drops, multi-select

extension EditorModel {
    /// Adds video files chosen together. Chapters of one recording become one input; every other
    /// recording gets its own, placed after the previous video so they play in turn; files already
    /// in the project are skipped. `asCamera` opens a lane that plays alongside the others
    /// (picture-in-picture) rather than after them.
    func addVideos(at urls: [URL], asCamera: Bool = false) {
        let plan = InputPlanning.plan(adding: urls, to: project, asCamera: asCamera) { location.resolve($0) }
        addingVideos { addVideos(plan, asCamera: asCamera, notes: &$0) }
    }

    /// A session's clips from the Logbook (#930), each following the line-up it has there. Those with all their files are
    /// planned as any videos are. A recording with a file missing is one input whatever the plan would make of its names:
    /// the files after the missing one are still the recording's, at their own moments (#1089).
    func addClips(_ clips: [LogbookOpenRequest.Clip], ofSession sessionID: UUID) {
        func link(_ clip: LogbookOpenRequest.Clip) -> LogbookClipLink {
            LogbookClipLink(clipID: clip.record.id, sessionID: sessionID)
        }
        func path(_ url: URL) -> String { url.standardizedFileURL.path }
        let links = Dictionary(
            clips.compactMap { clip in clip.recording.files.first.map { (path($0), link(clip)) } }
        ) { first, _ in first }
        // The Logbook can have a file of such a recording as a clip of its own too, which is not a second one here.
        let held = Set(clips.filter { $0.recording.leftOut != nil }.flatMap(\.recording.files).map(path))
        addingVideos { notes in
            var whole: [URL] = []
            @MainActor func addWhole() {
                let plan = InputPlanning.plan(adding: whole, to: project) { location.resolve($0) }
                addVideos(plan, asCamera: false, links: links, notes: &notes)
                whole = []
            }
            for clip in clips {
                let recording = clip.recording
                guard recording.leftOut != nil else {
                    whole += recording.files.filter { !held.contains(path($0)) }
                    continue
                }
                addWhole()
                addVideoGroup(recording.files, gaps: recording.gaps, asCamera: false, link: link(clip))
                notes += Self.joined(recording.files).map { [$0] } ?? []
            }
            addWhole()
        }
    }

    /// Runs `add`, which adds videos and notes what the status line says of them.
    private func addingVideos(_ add: (inout [String]) -> Void) {
        var notes: [String] = []
        addingFiles { add(&notes) }
        if !notes.isEmpty { statusMessage = notes.joined(separator: " ") }
        videoAddNote = notes.isEmpty ? nil : statusMessage
    }

    private static func joined(_ files: [URL]) -> String? {
        guard files.count > 1 else { return nil }
        let names = files.dropFirst().map(\.lastPathComponent).joined(separator: ", ")
        return "Joined \(files.count - 1) chapter\(files.count == 2 ? "" : "s") (\(names)) onto "
            + "\(files[0].deletingPathExtension().lastPathComponent); remove any in the Files section."
    }

    /// Says what of the session's clips the video was made without (#1089), and has it said again with what the first
    /// compile says (`sayWhatWasLeftOut`).
    func sayLeftOut(_ words: String) {
        following.leftOut = words
        statusMessage = [words, statusMessage].compactMap(\.self).joined(separator: " ")
    }

    /// Called when the new video's first compile is done: what it said of the files added, their line-up or their crop,
    /// replaced the words. Once only, and never by a later compile. No Undo takes them away: what the line says of a
    /// step goes with that step, and the file is still left out.
    func sayWhatWasLeftOut() {
        guard let words = following.leftOut else { return }
        following.leftOut = nil
        guard let said = statusMessage else {
            statusMessage = words
            return
        }
        // Nothing was said since.
        if said.contains(words) { return }
        if let note = statusNote, note.words == said { statusNote = note.following(words) }
        statusMessage = words + " " + said
    }

    private func addVideos(
        _ plan: [VideoAddition], asCamera: Bool, links: [String: LogbookClipLink] = [:], notes: inout [String]
    ) {
        for action in plan {
            switch action {
            case .alreadyPresent(let url, let owner):
                let label = project.input(owner)?.label ?? "the video"
                notes.append("\(url.lastPathComponent) is already part of \(label).")
            case .appendClips(let inputID, let files):
                appendRecording(files, to: inputID)
                notes.append(
                    "\(files.map(\.lastPathComponent).joined(separator: ", ")) joined "
                        + "\(project.input(inputID)?.label ?? "the clip"): they are later chapters of the same "
                        + "recording.")
            case .newInput(let files):
                addVideoGroup(
                    files, asCamera: asCamera, link: files.first.flatMap { links[$0.standardizedFileURL.path] })
                notes += Self.joined(files).map { [$0] } ?? []
            }
        }
    }

    /// Adds `url` as a video, joining the chapter files that follow it on disk.
    func addVideo(at url: URL) {
        addVideos(at: [url] + CameraChapters.following(url))
    }

    /// `link`: it is a Logbook clip, whose place the Logbook gives it once it has loaded (#930), and whose files the
    /// Logbook has end to end but for `gaps`, the seconds before a file by its index in `group` (#1089).
    private func addVideoGroup(
        _ group: [URL], gaps: [Int: Double] = [:], asCamera: Bool, link: LogbookClipLink?
    ) {
        guard let first = group.first else { return }
        var settings = VideoInputSettings()
        settings.logbookClip = link
        settings.clips = group.indices.dropFirst().map {
            VideoClip(source: MediaReference.make(for: group[$0], relativeTo: fileURL), gapBefore: gaps[$0] ?? 0)
        }
        let input = Input(
            label: first.deletingPathExtension().lastPathComponent,
            source: MediaReference.make(for: first, relativeTo: fileURL), kind: .video(settings))
        // A second recording plays *after* the first, so it fills the frame like the first one and
        // starts where the previous video ends. A second camera plays *alongside*, so it comes in
        // as picture-in-picture at the same time.
        let previous = project.videoInputs.last
        let follows = !asCamera ? previous : nil
        edit(asCamera ? "Add Camera" : settings.clips.isEmpty ? "Add Clip" : "Add Clip with Chapters") { project in
            let cameras = project.videoInputs.count
            project.inputs.append(input)
            project.bindOrphanObjects()
            let bound = project.displayObjects.contains { $0.inputID == input.id }
            if !bound {
                // No template object was waiting: the first camera fills the frame, later ones start
                // as picture-in-picture so they show up at once.
                let pip = asCamera && cameras > 0
                let frame = LayoutPreset.pictureInPicture.frames(count: cameras + 1)[min(cameras, 2)] ?? .full
                var object = DisplayObject.makeDefault(kind: .video(VideoObjectParams()), inputID: input.id, index: 0)
                object.label = cameras == 0 ? "Camera" : input.label
                object.frame = pip ? frame : .full
                project.displayObjects.insert(object, at: cameras == 0 ? 0 : project.videoObjects.count)
            }
        }
        noteAdded(input.id, isData: false)
        pendingFill.append(input.id)
        selectedInputID = input.id
        selectedObjectID = nil
        noteForLogbook(input.id, isLinked: link != nil)
        if link == nil, let follows, let end = end(of: follows) {
            setOffset(of: input.id, to: end, name: "Add Clip")
            leaveRecordingPause(before: input.id, after: follows, nextFile: group[0])
        }
        if gaps.isEmpty { fillGaps(in: input.id, files: group, firstClipIndex: 0) }
    }

    /// Called after every compile: crops the videos just added so that each fills the frame, now
    /// that their sizes are known (#705). A camera whose shape is not the frame's would otherwise
    /// play with a bar either side, the default layout's gauges half on each.
    ///
    /// **Only for a video the user just added**, as a step of Undo of its own: opening a saved
    /// project never crops anything. Always its own step, so Undo Fill the Frame puts the bars back
    /// at once (#705); with a data file in the same addition it waits for what follows the data —
    /// its sync, a motion sync under way, its circuit — so that all of that is folded into the
    /// addition's step first (#867) and the crop is the step after it.
    func applyPendingFill() {
        guard !pendingFill.isEmpty, let loaded, !addedDataIsPending, motionSyncTask == nil else { return }
        let sizes = loaded.mediaInfo.filter(\.value.hasVideo).mapValues {
            PictureSize(width: $0.width, height: $0.height)
        }
        // One that is gone or cannot be read is not waited for.
        let ready = pendingFill.filter { sizes[$0] != nil || project.input($0) == nil || problems[$0] != nil }
        guard !ready.isEmpty else { return }
        pendingFill.removeAll(where: ready.contains)
        var filled: [String] = []
        edit("Fill the Frame") { project in
            for id in ready where project.fillFrame(withNew: id, sizes: sizes) {
                filled.append(project.input(id)?.label ?? "The clip")
            }
        }
        guard !filled.isEmpty else { return }
        let note =
            "Cropped \(filled.formatted(.list(type: .and))) to fill the frame: Reset Crop, in the clip's "
            + "inspector, shows the whole picture."
        let added = statusMessage == videoAddNote ? videoAddNote.map { $0 + " " } : nil
        noteStep((added ?? "") + note)
        videoAddNote = nil
    }

    /// Appends a recording to a lane; the pause between the recordings becomes a gap.
    private func appendRecording(_ files: [URL], to inputID: InputID) {
        guard let input = project.input(inputID), case .video(let settings) = input.kind else { return }
        let previous = settings.clips.last.map { location.resolve($0.source) } ?? location.resolve(input.source)
        let firstNewIndex = settings.clips.count
        let references = files.map { VideoClip(source: MediaReference.make(for: $0, relativeTo: fileURL)) }
        updateInput(inputID, name: "Add Recording") { input in
            guard case .video(var settings) = input.kind else { return }
            settings.clips.append(contentsOf: references)
            input.kind = .video(settings)
        }
        selectedInputID = inputID
        fillGaps(in: inputID, files: [previous] + files, firstClipIndex: firstNewIndex)
    }

    /// Recordings used to share a lane, where the camera's pause between them became a clip gap.
    /// They are separate inputs now, so the same pause becomes the offset between them — a data
    /// log stays lined up across the join either way.
    private func leaveRecordingPause(before inputID: InputID, after previous: Input, nextFile: URL) {
        guard case .video(let settings) = previous.kind else { return }
        let last = settings.clips.last.map { location.resolve($0.source) } ?? location.resolve(previous.source)
        guard let end = end(of: previous) else { return }
        Task {
            guard let pause = await RecordingGaps.pause(between: last, and: nextFile), pause > 0.25,
                // The Logbook has it by now, and has put it where it belongs (#930).
                project.input(inputID)?.logbookClip == nil
            else { return }
            asPartOfAdding([inputID]) { setOffset(of: inputID, to: end + pause, name: "Set Gap from Camera Clock") }
            noteStep(
                "Left a \(Self.clock(pause)) gap before \(nextFile.lastPathComponent): the camera was stopped that "
                    + "long (drag its bar on the timeline to change it).")
        }
    }

    /// Where consecutive files are not chapters of one recording, and both carry a clock, leaves
    /// the real pause between them as the clip's gap so a data log stays lined up across the join.
    /// `files[0]` precedes the clip at `firstClipIndex`.
    private func fillGaps(in inputID: InputID, files: [URL], firstClipIndex: Int) {
        let boundaries = zip(files, files.dropFirst()).enumerated().filter { _, pair in
            CameraChapters.next(after: pair.0)?.standardizedFileURL.path != pair.1.standardizedFileURL.path
        }
        guard !boundaries.isEmpty else { return }
        Task {
            for (offset, pair) in boundaries {
                guard let gap = await RecordingGaps.pause(between: pair.0, and: pair.1), gap > 0.25 else { continue }
                let index = firstClipIndex + offset
                asPartOfAdding([inputID]) {
                    updateInput(inputID, name: "Set Gap from Camera Clock") { input in
                        guard case .video(var settings) = input.kind, settings.clips.indices.contains(index) else {
                            return
                        }
                        settings.clips[index].gapBefore = gap
                        input.kind = .video(settings)
                    }
                }
                noteStep(
                    "Left a \(Self.clock(gap)) gap before \(pair.1.lastPathComponent): the camera was stopped that "
                        + "long (Files section ▸ Gap before).")
            }
        }
    }

    /// Seconds as m:ss, or h:mm:ss past an hour. Shared with the sidebar.
    static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds.rounded())
        return whole >= 3600
            ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
    }

    func addData() {
        guard let url = OpenPanels.chooseData() else { return }
        addData(at: url)
    }

    /// Adds a data file, asking first whose it is when the project has data already (#841).
    /// `fromLogbook`: the file is a Logbook session's own — a project made from the session, or the
    /// session added to this one — so its being in the logbook is no news (#869).
    func addData(at url: URL, fromLogbook: Bool = false) { addDataFiles([url], fromLogbook: fromLogbook) }

    /// The data file of a new video's session (#930): its clips follow the session's line-up, so whose it is
    /// has to be known before the file is read.
    func addSessionData(at url: URL, entryID: UUID) {
        if let refusal = DataFileCheck.refusal(of: url) {
            statusMessage = refusal
        } else {
            addDataInput(at: url, fromLogbook: true, entryID: entryID)
        }
    }

    /// Adds data files chosen or dropped together. A file no importer knows is refused in words, as
    /// the Logbook refuses it (#668). When the Logbook is filled from projects and the project has
    /// data already — or after the first of several — the files the Logbook does not know are asked
    /// about in one sheet (`askWhoseFiles`); the rest are added at once. A file the project has
    /// already is not added again: the status line says so and its input is chosen (#892).
    func addDataFiles(_ urls: [URL], fromLogbook: Bool = false) {
        var files: [URL] = []
        for url in urls {
            if let refusal = DataFileCheck.refusal(of: url) {
                statusMessage = refusal
            } else if let present = InputPlanning.dataInput(
                holding: url, in: project, resolve: { location.resolve($0) })
            {
                statusMessage = InputPlanning.alreadyHas(url, as: project.input(present)?.label)
                selectedInputID = present
                selectedObjectID = nil
            } else if !files.contains(where: { $0.standardizedFileURL.path == url.standardizedFileURL.path }) {
                files.append(url)
            }
        }
        guard !files.isEmpty else { return }
        let hasData = !project.dataInputs.isEmpty
        guard UserDefaults.standard.value(for: Preferences.logbookAutoAdd), hasData || files.count > 1 else {
            addingFiles { files.forEach { addDataInput(at: $0, fromLogbook: fromLogbook) } }
            return
        }
        // A file from the Logbook is asked about only if the Logbook no longer knows it (#853).
        askWhoseFiles(files, projectHasData: hasData, fromLogbook: fromLogbook)
    }

    /// Adds the data file at `url` as an input, one step of Undo, and enters it in the logbook once
    /// it has loaded — as `owner` says, when the user was asked whose it is. What follows once it
    /// has loaded — its circuit's definition, its sync, its details — is part of that step (#867).
    /// `entryID`: the session it is, when the Logbook handed it over; else it is found once it has loaded.
    func addDataInput(
        at url: URL, owner: ProjectLogbook.Owner? = nil, fromLogbook: Bool = false, entryID: UUID? = nil
    ) {
        var settings = DataInputSettings()
        settings.logbookEntryID = entryID
        // A session's file is read and shown as the Logbook has it from the start (#933).
        if project.newDataFollowsLogbook {
            settings.logbookMapping = entryID.flatMap(logbookEntry).flatMap(mappingInForce(for:))
        }
        // And has its laps from there (#934), before it is read once without them.
        if let entry = entryID.flatMap(logbookEntry) {
            // It is worked on as the session is (#935).
            if let processing = processingInForce(for: entry) { settings.followProcessing(processing) }
            settings.followsLogbookLaps = true
            if let setup = lapSetup(ofSession: entry.id) { settings.takeLaps(setup) }
        }
        let input = Input(
            label: url.deletingPathExtension().lastPathComponent,
            source: MediaReference.make(for: url, relativeTo: fileURL), kind: .data(settings))
        addingFiles {
            edit("Add Data") { project in
                project.inputs.append(input)
                project.bindOrphanObjects()
            }
            noteAdded(input.id, isData: true)
            following.addedData.insert(input.id)
            following.added.add([input.id], saves: document.saves)
            following.byHand.watch(document.project)
        }
        selectedInputID = input.id
        selectedObjectID = nil
        pendingAutoSync = input.id
        pendingTrackLookup = input.id
        pendingDetails = input.id
        pendingLogbook.append(PendingLogbookEntry(id: input.id, owner: owner, fromLogbook: fromLogbook))
    }

    func addImage(at url: URL) {
        let input = Input(
            label: url.deletingPathExtension().lastPathComponent,
            source: MediaReference.make(for: url, relativeTo: fileURL), kind: .image(ImageInputSettings()))
        edit("Add Image") { $0.inputs.append(input) }
        selectedInputID = input.id
    }

    /// Files dropped on the window: videos (joined into recordings), images, or data logs. A
    /// folder is none of them and is not added; the status line says what to do with it (#466).
    func addDroppedFiles(_ urls: [URL]) {
        let dropped = InputPlanning.sort(dropped: urls)
        // One drop is one step of Undo, with what follows from its data file (#867).
        addingFiles {
            dropped.images.forEach { addImage(at: $0) }
            if !dropped.data.isEmpty { addDataFiles(dropped.data) }
            // With the chapters that follow on disk, as Add Clip… brings them (#468).
            if !dropped.videos.isEmpty { addVideos(at: CameraChapters.completing(dropped.videos)) }
        }
        // Last, so that it is what the status line is left saying.
        if let refusal = Self.refusal(ofFolders: dropped.folders) { statusMessage = refusal }
    }

    /// Why dropped folders were not added, and where they do go.
    static func refusal(ofFolders folders: [URL]) -> String? {
        guard let first = folders.first else { return nil }
        let packages = [ProjectLocation.packageExtension, ProjectLocation.legacyPackageExtension]
        let projects = folders.filter { packages.contains($0.pathExtension.lowercased()) }
        if projects.count == folders.count {
            return "“\(first.lastPathComponent)” is an Onboard Studio video, not a file to add to this one: open it "
                + "with File ▸ Open…."
        }
        let name = folders.count == 1 ? "“\(first.lastPathComponent)” is a folder" : "Those are folders"
        return "\(name), and a video takes files: drop the clips and data files inside, or enter the "
            + "folder in the Logbook with File ▸ Add Files to Logbook…."
    }
}
