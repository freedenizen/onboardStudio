import Foundation
import Importers
import MediaKit
import ProjectModel

/// Templates and media relinking.
extension EditorModel {
    // MARK: - Templates and relinking

    func apply(_ template: ProjectTemplate) {
        edit("Apply Template \(template.name)") { template.apply(to: &$0) }
        selectedObjectID = nil
        selectedSegmentID = nil
    }

    func applyTemplate(at url: URL) {
        do { apply(try ProjectTemplate(data: Data(contentsOf: url))) } catch { errorMessage = "\(error)" }
    }

    func importTemplate() {
        guard let url = OpenPanels.chooseTemplate(title: "Apply Template") else { return }
        applyTemplate(at: url)
    }

    /// Video ▸ Save as Template… — a sheet with the name and a picture of what is saved (#44).
    func saveAsTemplate() { showSaveTemplate = true }

    /// Saves this project's layout to the library as `name`, replacing a template of that name.
    func saveTemplate(named name: String) {
        do {
            let entry = try TemplateLibrary.app.save(ProjectTemplate(name: name, project: project), name: name)
            NotificationCenter.default.post(name: .templatesChanged, object: nil)
            statusMessage =
                "Saved the template “\(entry.name)”. Start a video from it in the Templates window or with "
                + "File ▸ New from Template."
        } catch let error as TemplateLibraryError {
            errorMessage = error.description
        } catch {
            errorMessage = "The template could not be saved: \(error.localizedDescription)"
        }
    }

    // MARK: - Embedded telemetry and timestamp sync

    /// Adds the GoPro telemetry embedded in a video as a data input that follows the video.
    func useEmbeddedTelemetry(of videoID: InputID) {
        guard let video = project.input(videoID) else { return }
        let input: Input
        if loaded?.mediaInfo[videoID]?.hasGPMF == true {
            input = Input(
                label: "\(video.label) GPS", source: video.source,
                kind: .data(DataInputSettings(importerID: GoProImporter.id)), sync: video.sync)
        } else if let companion = loaded?.mediaInfo[videoID]?.companion {
            // Sidecar logs (DJI SRT, Garmin FIT) start with the video, so they share its sync.
            input = Input(
                label: "\(video.label) \(companion.displayName)",
                source: MediaReference.make(for: companion.url, relativeTo: fileURL),
                kind: .data(DataInputSettings(importerID: companion.importerID)), sync: video.sync)
        } else {
            return
        }
        edit("Use Camera Telemetry") { project in
            project.inputs.append(input)
            project.bindOrphanObjects()
        }
        selectedInputID = input.id
        selectedObjectID = nil
        statusMessage = "Added the telemetry recorded with \(video.label)."
    }

    /// Lines `dataID` up with the first video by correlating the video's motion with the log's
    /// speed. Runs in the background; the status line shows progress and the result.
    ///
    /// `partOfAdding`: the file was just added and its clock disagrees with the video's, so this is
    /// what adding it does, and the line-up joins that step of Undo (#867) — unless the clocks and
    /// the Logbook put the file in doubt: then it is *Line Up Data from Another Session*, a step of
    /// its own that the status line says Undo takes back (#860). Chosen by hand, it is always a
    /// step of its own.
    func motionSync(_ dataID: InputID, partOfAdding: Bool = false) {
        guard motionSyncTask == nil, let session = sessions[dataID], let video = project.videoInputs.first,
            let info = loaded?.mediaInfo[video.id]
        else { return }
        let url = loaded?.mediaURLs[video.id] ?? location.resolve(video.source)
        let videoSync = video.sync
        let duration = info.duration
        statusMessage = "Analysing the clip's motion…"
        motionSyncProgress = 0
        motionSyncTask = Task {
            defer {
                motionSyncTask = nil
                // A video's crop waits for the line-up of the data added with it (#867).
                applyPendingFill()
                // The Logbook is asked for the clip's session with the match just made (#930).
                askForClips()
            }
            do {
                let place = try await Task.detached(priority: .userInitiated) {
                    try await ClipPlacing.byMotion(
                        file: url, duration: duration, session: session, video: videoSync,
                        progress: { fraction in
                            Task { @MainActor in self.motionSyncProgress = fraction }
                        })
                }.value
                motionSyncProgress = nil
                following.matched = FollowingState.Matched(data: dataID, clip: video.id, place: place)
                // The Logbook has it by now (#930).
                guard !project.takesSyncFromLogbook(dataID) else { return }
                guard let place, let suggestion = place.match else {
                    errorMessage = "No motion pattern in the clip matched the data."
                    return
                }
                // What the clocks and the Logbook say decides how sure the sentence is (#860).
                let doubt = motionSyncDoubt(for: dataID)
                let lineUp = {
                    self.updateInput(dataID, name: MotionSync.undoName(for: doubt), byApp: partOfAdding) {
                        $0.sync = place.sync
                    }
                }
                if partOfAdding, !Self.asksWhose(doubt) { asPartOfAdding([dataID], lineUp) } else { lineUp() }
                if partOfAdding { following.byHand.appPlaced(dataID, at: place.sync) }
                noteStep(suggestion.sentence(doubt))
            } catch is CancellationError {
                motionSyncProgress = nil
                statusMessage = "Motion sync cancelled."
            } catch {
                motionSyncProgress = nil
                errorMessage = "Motion sync failed: \(error)"
            }
        }
    }

    func cancelMotionSync() { motionSyncTask?.cancel() }

    /// Whether the line-up asks whether the file is the video's at all (#860).
    static func asksWhose(_ doubt: MotionSync.Doubt) -> Bool {
        if case .askWhose = doubt { return true }
        return false
    }

    /// What else is known of `dataID` beside its motion match (#860): how far the first video's
    /// clock puts it from the log, whether that clock is its GPS clock, and whether the Logbook has
    /// the video as a clip of another session than the file's. Asked only once the match is made,
    /// by which time a file just added has been entered in the Logbook.
    func motionSyncDoubt(for dataID: InputID) -> MotionSync.Doubt {
        guard let gap = timestampClockGap(for: dataID), let video = project.videoInputs.first,
            let input = project.input(dataID)
        else { return .none }
        let logbook = AppLogbook.shared
        let videoURL = loaded?.mediaURLs[video.id] ?? location.resolve(video.source)
        let videoSession = ProjectLogbook.sessionOfClip(at: videoURL, logbook: logbook)
        let fileSession = ProjectLogbook.sessionOfFirstFile(
            entryID: input.dataSettings?.logbookEntryID, joinedTo: input.dataSettings?.joinedLogbookEntryID,
            at: dataFileURL(of: input), logbook: logbook)
        return MotionSync.doubt(
            gap: gap.seconds, gpsClock: gap.videoClock == TimestampSync.goProGPSClock,
            videoSession: videoSession.map { ($0.id, Self.sessionTitle($0)) }, fileSession: fileSession?.id)
    }

    /// The video's recording start on the wall clock, from its GPS clock or creation date.
    func recordingStart(of video: Input) -> (epoch: Double, source: String)? {
        guard let info = loaded?.mediaInfo[video.id] else { return nil }
        let url = loaded?.mediaURLs[video.id] ?? location.resolve(video.source)
        return TimestampSync.recordingStart(of: url, info: info)
    }

    /// Sync settings that line `dataID` up with the first video by timestamps, if both carry a clock
    /// and the clocks agree that the video was recorded while the data was being logged.
    /// The Logbook places the session's clips by the same step (`ClipPlacing`, #928).
    func suggestedSync(for dataID: InputID) -> (sync: SyncSettings, videoClock: String)? {
        guard let session = sessions[dataID], session.hasAbsoluteTime, let video = project.videoInputs.first,
            let start = recordingStart(of: video)
        else { return nil }
        return ClipPlacing.byClocks(start: start, runTime: videoRunTime, session: session, video: video.sync)
            .map { ($0.sync, start.source) }
    }

    /// How far the first video's clock puts it from `dataID`'s log, when the two do not overlap
    /// at all: the sign of a camera clock that was never set (#311).
    func timestampClockGap(for dataID: InputID) -> (seconds: Double, videoClock: String)? {
        guard let session = sessions[dataID], session.hasAbsoluteTime, let video = project.videoInputs.first,
            let start = recordingStart(of: video),
            let gap = TimestampSync.clockGap(data: session, videoStartEpoch: start.epoch, videoDuration: videoRunTime)
        else { return nil }
        return (gap, start.source)
    }

    /// Every video's length added up: the longest the first camera could have been running, as
    /// its chapters are separate inputs.
    private var videoRunTime: Double {
        project.videoInputs.reduce(0) { $0 + (loaded?.mediaInfo[$1.id]?.duration ?? 0) }
    }

    /// Why timestamps cannot sync `dataID`, in a sentence, when its clock and the video's disagree.
    func clockGapExplanation(for dataID: InputID) -> String? {
        guard let gap = timestampClockGap(for: dataID) else { return nil }
        let distance = MotionSync.distance(gap.seconds)
        let side = gap.seconds > 0 ? "after the log ends" : "before the log starts"
        // A GPS clock is right to the second and nobody sets it: when it disagrees, the file is in
        // doubt, not the clock (#860).
        let conclusion =
            gap.videoClock == TimestampSync.goProGPSClock
            ? "so this file was probably recorded at another time than the clip"
            : "so the camera's clock is probably wrong"
        return "The clip's \(gap.videoClock) puts it \(distance) \(side), \(conclusion)."
    }

    /// When the clocks would put `dataID` where the video never reaches, says so and matches the
    /// picture and the sound instead, which do not depend on the camera's clock (#311).
    func motionSyncIfClocksDisagree(_ dataID: InputID) {
        guard let explanation = clockGapExplanation(for: dataID) else { return }
        motionSync(dataID, partOfAdding: true)
        statusMessage =
            explanation
            + (motionSyncTask == nil ? " Use Synchronize with Clip… to line it up." : " Syncing by motion instead…")
    }

    /// Applies the timestamp-based sync to a data input.
    func autoSync(_ dataID: InputID) {
        guard let suggestion = suggestedSync(for: dataID) else {
            errorMessage = "Timestamps are missing: the data file or the clip has no usable clock."
            return
        }
        updateInput(dataID, name: "Auto-Sync from Timestamps") { $0.sync = suggestion.sync }
        statusMessage = "Synced from timestamps using the \(suggestion.videoClock)."
    }

    /// Points a missing or unreadable input at a new file.
    func relink(_ id: InputID) {
        guard let input = project.input(id) else { return }
        let url: URL? =
            switch input.kind {
            case .video, .audio: OpenPanels.chooseVideo(title: "Relink")
            case .image: OpenPanels.chooseImage()
            case .data: OpenPanels.chooseData()
            }
        guard let url else { return }
        // Another data file than the Logbook's session has no mapping (#933), laps (#934), processing (#935) or place
        // beside the session's own (#936) there.
        if let settings = input.dataSettings, settings.settingsSessionID != nil,
            settings.logbookMapping != nil || settings.followsLogbookLaps || settings.followsLogbookProcessing
                || settings.followsLogbookLineUp
        {
            return relinkFollower(input, to: url)
        }
        // Another recording than the Logbook's clip has no line-up there (#930).
        let follows = isSameRecording(input, at: url)
        updateInput(id, name: "Relink Input") {
            $0.source = MediaReference.make(for: url, relativeTo: fileURL)
            if !follows { $0.logbookClip = nil }
        }
    }
}
