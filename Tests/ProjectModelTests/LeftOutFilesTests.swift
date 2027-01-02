import ProjectModel
import Testing

@Suite("What a new video says it was made without (#1089)")
struct LeftOutFilesTests {
    @Test func words() {
        let has = "where the Logbook has"
        #expect(
            LeftOutFiles(missing: ["B.MP4"], isFollowed: true).words
                == "Left out B.MP4, which is not \(has) it: the video is black there.")
        #expect(LeftOutFiles(missing: ["C.MP4"], isFollowed: false).words == "Left out C.MP4, which is not \(has) it.")
        #expect(
            LeftOutFiles(missing: ["B.MP4", "D.MP4"], unplaced: ["C.MP4"], isFollowed: true).words
                == "Left out B.MP4 and D.MP4, which are not \(has) them, and C.MP4, whose place in the recording is "
                + "not known without them: the video is black there.")
        #expect(
            LeftOutFiles(missing: ["B.MP4"], unplaced: ["C.MP4", "D.MP4"], isFollowed: false).words
                == "Left out B.MP4, which is not \(has) it, and C.MP4 and D.MP4, whose place in the recording is not "
                + "known without it.")
    }

    @Test func aRecordingWithoutItsFirstFile() {
        #expect(
            LeftOutFiles.wholeRecording("A.MP4", files: 1)
                == "Left out A.MP4, which is not where the Logbook has it.")
        #expect(
            LeftOutFiles.wholeRecording("A.MP4", files: 3)
                == "Left out the recording that begins with A.MP4, which is not where the Logbook has it.")
    }
}
