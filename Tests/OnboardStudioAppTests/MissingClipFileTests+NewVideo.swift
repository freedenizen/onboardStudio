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
        PendingLogbookOpen.shared.request = await LogbookModel.shared.openRequest(for: entry, template: nil)
        EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        func isDone() -> Bool {
            !editor.sessions.isEmpty && !editor.addedDataIsPending && editor.compileReads == nil
                && editor.pendingFill.isEmpty && editor.loaded?.project == editor.project
        }
        var quiet = 0
        for _ in 0..<400 where quiet < 20 {
            quiet = isDone() ? quiet + 1 : 0
            try await Task.sleep(for: .milliseconds(25))
        }
        try #require(quiet == 20, "the video is not made")
        return editor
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
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        let two = directory.appending(path: "two.mp4")
        try FileManager.default.copyItem(at: directory.appending(path: "one.mp4"), to: two)
        var length = 0.0
        for name in ["one.mp4", "two.mp4", "three.mp4"] {
            length += try await MediaProbe.probe(directory.appending(path: name)).duration
        }
        var day = try #require(LogbookModel.shared.days.first { $0.id == entry.trackDayID })
        day.clips[0].durationSeconds = length
        day.clips[0].lineUpByHand(at: 5)
        LogbookModel.shared.saveDay(day)

        let whole = try await newVideo(from: entry)
        #expect(whole.statusMessage?.contains("Left out") == false)
        try FileManager.default.removeItem(at: two)
        let without = try await newVideo(from: entry)

        let (a, b) = (try #require(whole.project.videoInputs.first), try #require(without.project.videoInputs.first))
        #expect(a.sync == b.sync)
        let (data, same) = (whole.project.dataInputs.first?.sync, without.project.dataInputs.first?.sync)
        #expect(data != nil && data == same)
        let (last, moved) = (whole.chapters(of: a.id).last, without.chapters(of: b.id).last)
        #expect(last?.name == "three.mp4" && moved?.name == "three.mp4")
        #expect(abs((last?.start ?? 0) - (moved?.start ?? 9)) < 0.001)
        #expect(abs((whole.preview.compiled?.duration ?? 0) - (without.preview.compiled?.duration ?? 9)) < 0.01)

        // What plays at a moment of the recording, by file, in the preview and in an export alike.
        func played(_ editor: EditorModel, _ input: Input, at seconds: Double) throws -> String? {
            let track = try #require(editor.preview.compiled?.composition.tracks(withMediaType: .video).first)
            let time = CMTime(seconds: input.sync.startInProject + seconds, preferredTimescale: 600)
            return track.segments.first { !$0.isEmpty && $0.timeMapping.target.containsTime(time) }?
                .sourceURL?.lastPathComponent
        }
        #expect(try [1.5, 4.5, 7.5].map { try played(whole, a, at: $0) } == ["one.mp4", "two.mp4", "three.mp4"])
        #expect(try [1.5, 4.5, 7.5].map { try played(without, b, at: $0) } == ["one.mp4", nil, "three.mp4"])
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
        PendingLogbookOpen.shared.request = await LogbookModel.shared.openRequest(for: entry, template: nil)
        EditorView.openFromLogbook(into: editor, openWindow: EnvironmentValues().openWindow)
        #expect(editor.statusMessage?.hasPrefix("Left out two.mp4, which is not where") == true)
    }

    /// Undo of adding the files takes the sentence with them.
    @Test func undoTakesTheWordsWithTheFiles() async throws {
        let entry = try sessionWithTheMiddleFileMissing()
        defer { leaveNothing(entry) }
        let editor = try await newVideo(from: entry)
        #expect(editor.statusMessage?.contains("two.mp4") == true)
        while editor.undoManager?.canUndo == true {
            editor.undoManager?.undo()
            // As the window does when its undo manager has.
            editor.statusFollowsUndo(isUndo: true)
        }
        #expect(editor.document.project.inputs.isEmpty)
        #expect(editor.statusMessage?.contains("two.mp4") != true, "\(editor.statusMessage ?? "")")
    }
}
