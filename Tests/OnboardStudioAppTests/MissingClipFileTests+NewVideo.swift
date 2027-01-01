import AVFoundation
import Foundation
import MediaKit
import ProjectModel
import SwiftUI
import Testing

@testable import OnboardStudioApp

/// New Video from a session whose recording has a file that is not where it was (#1089). The video left it out without a
/// word, and had the files after it as a recording of their own, placed after the first.
extension MissingClipFileTests {
    /// New Video from `entry`, as the Logbook opens it, once all that follows from it is done.
    private func newVideo(from entry: LogbookEntry) async throws -> EditorModel {
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        editor.undoManager = UndoManager()
        editor.followDocument()
        PendingLogbookOpen.shared.add(await LogbookModel.shared.openRequest(for: entry, template: nil))
        EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        try await compiled(editor)
        try #require(!editor.sessions.isEmpty)
        return editor
    }

    /// Waits until the video is made as it is now, and nothing follows.
    private func compiled(_ editor: EditorModel) async throws {
        func isDone() -> Bool {
            !editor.addedDataIsPending && editor.compileReads == nil && editor.pendingFill.isEmpty
                && editor.project == editor.document.project && editor.loaded?.project == editor.project
        }
        var quiet = 0
        for _ in 0..<400 where quiet < 20 {
            quiet = isDone() ? quiet + 1 : 0
            try await Task.sleep(for: .milliseconds(25))
        }
        try #require(quiet == 20, "the video is not made")
    }

    @Test func aNewVideoHasTheFilesAfterAMissingOneAtTheirOwnMoments() async throws {
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        let videos = editor.project.videoInputs
        #expect(videos.count == 1, "\(videos.map { "\($0.label) at \($0.sync.startInProject)" })")
        let input = try #require(videos.first)
        guard case .video(let settings) = input.kind else { return }
        #expect(settings.clips.map { ($0.source.path as NSString).lastPathComponent } == ["three.mp4"])
        // The recording is 600 s long, and its first and last files 3 s each.
        #expect(abs((settings.clips.first?.gapBefore ?? 0) - 594) < 0.2)
        // What is said of it is not replaced by what the Logbook's line-up says after it.
        let said = editor.statusMessage ?? "nothing"
        #expect(said.hasPrefix("Left out two.mp4, which is not where the Logbook has it: the video is black there. "))
        #expect(said.contains("In step with the Logbook"), "\(said)")
    }

    /// The video made while a file was missing is the one made with them all, but for that file's picture: the data and
    /// the files after it are at the same moments.
    @Test func whatIsAfterTheMissingFileIsWhereItIsInTheWholeRecording() async throws {
        let names = ["GX010001.MP4", "GX020001.MP4", "GX030001.MP4"]
        let entry = try session([names])
        defer { leaveNothing(entry) }
        var length = 0.0
        for name in names { length += try await MediaProbe.probe(directory.appending(path: name)).duration }
        var day = try #require(LogbookModel.shared.days.first { $0.id == entry.trackDayID })
        day.clips[0].durationSeconds = length
        day.clips[0].lineUpByHand(at: 5)
        LogbookModel.shared.saveDay(day)

        let whole = try await newVideo(from: entry)
        #expect(whole.statusMessage?.contains("Left out") == false)
        try FileManager.default.removeItem(at: directory.appending(path: names[1]))
        let without = try await newVideo(from: entry)

        let (a, b) = (try #require(whole.project.videoInputs.first), try #require(without.project.videoInputs.first))
        #expect(a.sync == b.sync)
        let (data, same) = (whole.project.dataInputs.first?.sync, without.project.dataInputs.first?.sync)
        #expect(data != nil && data == same)
        let (last, moved) = (whole.chapters(of: a.id).last, without.chapters(of: b.id).last)
        #expect(last?.name == names[2] && moved?.name == names[2])
        #expect(abs((last?.start ?? 0) - (moved?.start ?? 9)) < 0.001)
        #expect(abs((whole.preview.compiled?.duration ?? 0) - (without.preview.compiled?.duration ?? 9)) < 0.01)

        // What plays at a moment of the recording, by file, in the preview and in an export alike.
        func played(_ editor: EditorModel, _ input: Input, at seconds: Double) throws -> String? {
            let track = try #require(editor.preview.compiled?.composition.tracks(withMediaType: .video).first)
            let time = CMTime(seconds: input.sync.startInProject + seconds, preferredTimescale: 600)
            return track.segments.first { !$0.isEmpty && $0.timeMapping.target.containsTime(time) }?
                .sourceURL?.lastPathComponent
        }
        #expect(try [1.5, 4.5, 7.5].map { try played(whole, a, at: $0) } == names)
        #expect(try [1.5, 4.5, 7.5].map { try played(without, b, at: $0) } == [names[0], nil, names[2]])
    }

    /// A recording whose first file is missing was dropped from the video without a word.
    @Test func aNewVideoSaysThatARecordingWasLeftOut() async throws {
        let entry = try session(.gone)
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(editor.project.videoInputs.isEmpty)
        let said = editor.statusMessage ?? "nothing"
        #expect(
            said.hasPrefix("Left out the recording that begins with one.mp4, which is not where the Logbook has it."),
            "\(said)")
    }

    /// The file that is there cannot be read, so the video never has a picture: what is missing is said all the same.
    @Test func aVideoThatCannotBeMadeStillSaysWhatIsMissing() async throws {
        let entry = try session(.unreadable)
        defer { leaveNothing(entry) }
        try FileManager.default.removeItem(at: directory.appending(path: "two.mp4"))
        let editor = EditorModel(document: ProjectDocument(), fileURL: nil)
        PendingLogbookOpen.shared.add(await LogbookModel.shared.openRequest(for: entry, template: nil))
        EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        #expect(editor.statusMessage?.hasPrefix("Left out two.mp4, which is not where") == true)
    }

    /// Of a session at a circuit, the line ends on the circuit and not on the line-up, which was said before it: both
    /// come in the first compile, and the words for the missing file stand before the last.
    @Test func atACircuitTheLineEndsOnTheCircuit() async throws {
        var entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        entry.circuitID = "Q173083"
        entry.lapTiming = .file()
        try AppLogbook.shared.save(entry)
        LogbookModel.shared.reload()
        entry = try #require(LogbookModel.shared.entry(id: entry.id))
        let editor = try await newVideo(from: entry)
        let recognised = "Recognised \(entry.circuitTitle)"
        let said = editor.activity.entries.map(\.text)
        let linedUp = try #require(said.firstIndex { $0.hasPrefix("In step with the Logbook") }, "\(said)")
        let circuit = try #require(said.firstIndex { $0.hasPrefix(recognised) }, "\(said)")
        #expect(linedUp < circuit)
        #expect(
            editor.statusMessage?.hasPrefix(
                "Left out two.mp4, which is not where the Logbook has it: the video is black there. " + recognised)
                == true, "\(said)")
    }

    /// It is said once: put away, it is not put back by the next compile, though a clip of the session that nothing lines
    /// up is still waited for.
    @Test func whatWasLeftOutIsSaidOnce() async throws {
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        try FileManager.default.copyItem(
            at: directory.appending(path: "one.mp4"), to: directory.appending(path: "b.mp4"))
        var day = try #require(LogbookModel.shared.days.first { $0.id == entry.trackDayID })
        day.clips.append(
            ClipRecord(
                path: directory.appending(path: "b.mp4").path, byteCount: 1, fingerprint: "not lined up",
                durationSeconds: 3, sessionID: entry.id, matchedBy: .byHand))
        LogbookModel.shared.saveDay(day)
        let editor = try await newVideo(from: entry)
        #expect(editor.project.videoInputs.count == 2)
        #expect(!editor.following.arriving.clips(saves: editor.document.saves).isEmpty, "both clips are lined up")
        #expect(editor.activity.entries.contains { $0.text.contains("Left out two.mp4") })

        for said in [nil, "Saved."] as [String?] {
            editor.statusMessage = said
            let before = editor.project.settings.frameRate
            editor.edit("Change Frame Rate") { $0.settings.frameRate = before + 1 }
            try await compiled(editor)
            #expect(editor.statusMessage?.contains("Left out") != true, "\(editor.statusMessage ?? "")")
        }
    }

    /// A camera of another shape is cropped to the frame as a step of its own. Its Undo takes what was said of the crop,
    /// and not that a file is left out, which it still is.
    @Test func undoOfTheCropLeavesWhatIsSaidOfTheMissingFile() async throws {
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        let tall = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-4x3-1s.mp4")
        for name in ["one.mp4", "three.mp4"] {
            let file = directory.appending(path: name)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.copyItem(at: tall, to: file)
        }
        let editor = try await newVideo(from: entry)
        let undo = try #require(editor.undoManager)
        let leftOut = "Left out two.mp4, which is not where the Logbook has it: the video is black there."
        let all = editor.statusMessage ?? "nothing"
        #expect(undo.undoActionName == "Fill the Frame" && all.hasPrefix(leftOut + " Cropped one"), "\(all)")
        undo.undo()
        // As the window does when its undo manager has.
        editor.statusFollowsUndo(isUndo: true)
        #expect(editor.statusMessage == leftOut)
        undo.redo()
        editor.statusFollowsUndo(isUndo: false)
        #expect(editor.statusMessage == all)
    }

    /// The Undo of adding the files takes what was said of their line-up.
    @Test func undoOfAddingTheFilesLeavesOnlyWhatIsSaidOfTheMissingOne() async throws {
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(editor.statusMessage?.contains("In step with the Logbook") == true)
        while editor.undoManager?.canUndo == true {
            editor.undoManager?.undo()
            editor.statusFollowsUndo(isUndo: true)
        }
        #expect(editor.document.project.inputs.isEmpty)
        #expect(
            editor.statusMessage
                == "Left out two.mp4, which is not where the Logbook has it: the video is black there.")
    }

    /// Two sessions asked for before either window is there: each is opened, in its own.
    @Test func twoNewVideosAtOnceAreEachTheirSessions() throws {
        let first = try session(.gone)
        defer { leaveNothing(first) }
        var second = first
        second.id = UUID()
        let requests = PendingLogbookOpen()
        for entry in [first, second] { requests.add(LogbookOpenRequest(entry: entry)) }
        #expect(requests.take()?.entry.id == first.id)
        #expect(requests.take()?.entry.id == second.id)
        #expect(requests.take() == nil)
    }

    // MARK: - Recordings that have all their files are planned as they always were

    /// The video's clips as the first file of each and those after it.
    private func clips(of editor: EditorModel) -> [[String]] {
        editor.project.videoInputs.map { input in
            guard case .video(let settings) = input.kind else { return [] }
            return ([input.source] + settings.clips.map(\.source)).map { ($0.path as NSString).lastPathComponent }
        }
    }

    /// The session with these clips, each by its files; those in `missing` are not there.
    private func session(_ recordings: [[String]], missing: Set<String> = []) throws -> LogbookEntry {
        let entry = try session(.gone)
        let video = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/test-3s.mp4")
        for name in Set(recordings.joined()).subtracting(missing) {
            try FileManager.default.copyItem(at: video, to: directory.appending(path: name))
        }
        var day = try #require(LogbookModel.shared.days.first { $0.id == entry.trackDayID })
        day.clips = recordings.map { names in
            let paths = names.map { directory.appending(path: $0).path }
            var clip = ClipRecord(
                path: paths[0], byteCount: 1, fingerprint: names.joined(), chapterPaths: Array(paths.dropFirst()),
                durationSeconds: Double(names.count) * 3, sessionID: entry.id, matchedBy: .byHand)
            clip.lineUpByHand(at: 0)
            return clip
        }
        LogbookModel.shared.saveDay(day)
        return entry
    }

    /// Chapters added to the Logbook in two goes are two clips there, with one time of the camera's clock: apart, they
    /// would play one over the other.
    @Test func chaptersTheLogbookHasApartAreOneClip() async throws {
        let entry = try session([["GX010001.MP4"], ["GX020001.MP4"]])
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(clips(of: editor) == [["GX010001.MP4", "GX020001.MP4"]])
        let first = LogbookModel.shared.clips(of: entry).first?.id
        #expect(editor.project.videoInputs.first?.logbookClip?.clipID == first && first != nil)
    }

    /// One that is a clip of its own and a chapter of the recording is in the video once, with a file of the recording
    /// missing or not.
    @Test(arguments: [[], ["GX020001.MP4"]] as [Set<String>])
    func aChapterTheLogbookHasTwiceIsInTheVideoOnce(missing: Set<String>) async throws {
        let all = ["GX010001.MP4", "GX020001.MP4", "GX030001.MP4"]
        let entry = try session([all, ["GX030001.MP4"]], missing: missing)
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(clips(of: editor) == [all.filter { !missing.contains($0) }])
    }

    /// Recordings with all their files keep their places among the others.
    @Test func aRecordingWithAMissingFileIsAmongTheOthersInOrder() async throws {
        let all = ["GX010002.MP4", "GX020002.MP4", "GX030002.MP4"]
        let entry = try session([["GX010001.MP4"], all, ["GX010003.MP4"]], missing: ["GX020002.MP4"])
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(clips(of: editor) == [["GX010001.MP4"], ["GX010002.MP4", "GX030002.MP4"], ["GX010003.MP4"]])
    }
}
