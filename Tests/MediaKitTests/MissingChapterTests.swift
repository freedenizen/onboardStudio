import AVFoundation
import Foundation
import ProjectModel
import Testing

@testable import MediaKit

/// A recording in files of three seconds, one or more of the later ones not where they were (#1086). The Logbook has it
/// at its full length, and laps and corners are found in it by that.
@Suite("A recording with a later file missing (#1086)", .media)
struct MissingChapterTests {
    /// A recording in a folder of its own, its files numbered from 1.
    private struct Chapters {
        let folder = FileManager.default.temporaryDirectory.appending(path: "chapters-\(UUID().uuidString)")
        let files: [URL]
        var clip: ClipRecord

        init(_ count: Int = 3, missing: Set<Int> = [], length: Double?) throws {
            files = (1...count).map { [folder] in folder.appending(path: "\($0).mp4") }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, file) in files.enumerated() where !missing.contains(index + 1) {
                try FileManager.default.copyItem(at: RecordingAssetTests.video, to: file)
            }
            clip = ClipRecord(
                path: files[0].path, byteCount: 1, fingerprint: "x", chapterPaths: files.dropFirst().map(\.path),
                durationSeconds: length)
        }

        func remove() { try? FileManager.default.removeItem(at: folder) }

        /// The file whose picture is shown at `seconds` into the recording, by name; `nil` where there is none.
        func shown(at seconds: Double) async throws -> String? {
            // Where a corner at `seconds` is looked for, as Watch and Analysis do: by the length the Logbook has.
            let length = clip.durationSeconds ?? Double(files.count) * 3
            let place = try #require(
                CornerFootage.recordingRange(
                    of: seconds...(seconds + 0.5), recordings: [.init(start: 0, duration: length)]))
            let opened = try await RecordingAsset.open(clip)
            let range = try opened.pictured(of: place.range)
            let track = try #require(try await opened.asset.loadTracks(withMediaType: .video).first)
            let time = CMTime(seconds: range.lowerBound, preferredTimescale: 600)
            return (track as? AVCompositionTrack)?.segments.first {
                !$0.isEmpty && $0.timeMapping.target.containsTime(time)
            }?.sourceURL?.lastPathComponent
        }
    }

    private func shown(at seconds: Double, missing: Int) async throws -> String? {
        let chapters = try Chapters(missing: [missing], length: 9)
        defer { chapters.remove() }
        return try await chapters.shown(at: seconds)
    }

    @Test func allThere() async throws {
        #expect(try await shown(at: 4.5, missing: 0) == "2.mp4")
        #expect(try await shown(at: 7.5, missing: 0) == "3.mp4")
    }

    /// The last file missing: what is in it is said to be missing.
    @Test func theLastMissing() async throws {
        #expect(try await shown(at: 4.5, missing: 3) == "2.mp4")
        await #expect(throws: RecordingAsset.OpeningProblem.laterFilesMissing(["3.mp4"])) {
            _ = try await shown(at: 7.5, missing: 3)
        }
    }

    /// The middle one missing: the last is still at its own moment, and not at the missing one's.
    @Test func theMiddleOneMissing() async throws {
        #expect(try await shown(at: 1.5, missing: 2) == "1.mp4")
        await #expect(throws: RecordingAsset.OpeningProblem.laterFilesMissing(["2.mp4"])) {
            _ = try await shown(at: 4.5, missing: 2)
        }
        #expect(try await shown(at: 7.5, missing: 2) == "3.mp4")
    }

    /// The file after the missing one begins where it did, to the frame.
    @Test func theFileAfterBeginsAtItsOwnMoment() async throws {
        let whole = try Chapters(length: nil)
        defer { whole.remove() }
        let length = try await RecordingAsset.open(whole.clip).asset.load(.duration).seconds
        let chapters = try Chapters(missing: [2], length: length)
        defer { chapters.remove() }
        let opened = try await RecordingAsset.open(chapters.clip)
        let missing = try #require(opened.missing)
        #expect(abs(missing.start - length / 3) < 0.001 && abs(missing.end - length * 2 / 3) < 0.001)
        #expect(try await abs(opened.asset.load(.duration).seconds - length) < 0.001)
    }

    /// Two apart are missing: how long each was is not known, so the one between them has no place, and is not shown.
    /// Those before and after both still have theirs.
    @Test func twoMissingWithOneBetween() async throws {
        let chapters = try Chapters(5, missing: [2, 4], length: 15)
        defer { chapters.remove() }
        #expect(try await chapters.shown(at: 1.5) == "1.mp4")
        for seconds in [4.5, 7.5, 10.5] {
            await #expect(throws: RecordingAsset.OpeningProblem.laterFilesMissing(["2.mp4", "4.mp4"])) {
                _ = try await chapters.shown(at: seconds)
            }
        }
        #expect(try await chapters.shown(at: 13.5) == "5.mp4")
    }

    /// The Logbook has no length, or one read without the missing file: nothing says where the files after it are.
    @Test(arguments: [nil, 6.0])
    func aLengthThatDoesNotSayHowLongTheMissingFileWas(length: Double?) async throws {
        let chapters = try Chapters(missing: [2], length: length)
        defer { chapters.remove() }
        #expect(try await chapters.shown(at: 1.5) == "1.mp4")
        await #expect(throws: RecordingAsset.OpeningProblem.laterFilesMissing(["2.mp4"])) {
            _ = try await chapters.shown(at: 4.5)
        }
    }

    // MARK: - For a video (#1089)

    /// The recording as a new video has it: its files by name, with the whole seconds before each.
    private struct Placed {
        let files: [String]
        let gaps: [Int: Double]
        let leftOut: LeftOutFiles?
    }

    private func placed(_ count: Int = 3, missing: Set<Int>, length: Double?) async throws -> Placed? {
        let chapters = try Chapters(count, missing: missing, length: length)
        defer { chapters.remove() }
        guard let placed = await RecordingAsset.placed(chapters.clip) else { return nil }
        return Placed(
            files: placed.files.map(\.lastPathComponent), gaps: placed.gaps.mapValues { $0.rounded() },
            leftOut: placed.leftOut)
    }

    @Test func aVideoHasTheFilesAfterTheGapAtTheirOwnMoments() async throws {
        let whole = try #require(try await placed(missing: [], length: 9))
        #expect(whole.files == ["1.mp4", "2.mp4", "3.mp4"] && whole.gaps.isEmpty && whole.leftOut == nil)
        let middle = try #require(try await placed(missing: [2], length: 9))
        #expect(middle.files == ["1.mp4", "3.mp4"] && middle.gaps == [1: 3])
        #expect(middle.leftOut == LeftOutFiles(missing: ["2.mp4"], isFollowed: true))
        let last = try #require(try await placed(missing: [3], length: 9))
        #expect(last.files == ["1.mp4", "2.mp4"] && last.gaps.isEmpty)
        #expect(last.leftOut == LeftOutFiles(missing: ["3.mp4"], isFollowed: false))
        let none = try await placed(missing: [1], length: 9)
        #expect(none?.files == nil)
    }

    /// As `twoMissingWithOneBetween`: the one between is not put at a moment that may not be its own.
    @Test func aVideoLeavesOutTheFileBetweenTwoMissing() async throws {
        let found = try #require(try await placed(6, missing: [2, 4], length: 18))
        #expect(found.files == ["1.mp4", "5.mp4", "6.mp4"] && found.gaps == [1: 9])
        #expect(
            found.leftOut == LeftOutFiles(missing: ["2.mp4", "4.mp4"], unplaced: ["3.mp4"], isFollowed: true))
    }

    @Test(arguments: [nil, 6.0])
    func aVideoLeavesOutWhatNothingPlaces(length: Double?) async throws {
        let found = try #require(try await placed(missing: [2], length: length))
        #expect(found.files == ["1.mp4"] && found.gaps.isEmpty)
        #expect(found.leftOut == LeftOutFiles(missing: ["2.mp4"], unplaced: ["3.mp4"], isFollowed: false))
    }

    /// Only the first file has a bookmark: the whole recording moved to another folder is found by it, the later files
    /// beside the first. One that was left behind is used where it is.
    @Test func aRecordingMovedToAnotherFolder() async throws {
        var chapters = try Chapters(length: 9)
        defer { chapters.remove() }
        chapters.clip.bookmark = try chapters.files[0].bookmarkData()
        let moved = chapters.folder.appending(path: "moved")
        try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
        for file in chapters.files.prefix(2) {
            try FileManager.default.moveItem(at: file, to: moved.appending(path: file.lastPathComponent))
        }
        let files = try #require(RecordingAsset.files(of: chapters.clip)).map { $0.resolvingSymlinksInPath().path }
        let wanted = [moved.appending(path: "1.mp4"), moved.appending(path: "2.mp4"), chapters.files[2]]
        #expect(files == wanted.map { $0.resolvingSymlinksInPath().path })
        #expect(try await chapters.shown(at: 4.5) == "2.mp4")
        #expect(try await chapters.shown(at: 7.5) == "3.mp4")
    }

    /// The picture beside a line in Start/Finish and Sectors… is of the same moments.
    @Test @MainActor func theStillsOfIt() async throws {
        let chapters = try Chapters(missing: [3], length: 9)
        defer { chapters.remove() }
        let stills = ClipStills()
        #expect(await stills.open(chapters.clip, mounting: false) == .success(9))
        let missing = try #require(stills.missing(of: chapters.clip.id))
        #expect(missing.names == ["3.mp4"] && missing.contains(7.5) && !missing.contains(4.5))
        await stills.close().value
    }
}
