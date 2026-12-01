import Foundation
import Testing

@testable import GPMFKit

/// #757: errors a camera's video can raise while it is read for its GPS say what is wrong in the
/// driver's words, not "The operation couldn't be completed. (… error 0.)".
@Suite("GoPro read errors in the driver's words (#757)")
struct GoProErrorWordsTests {
    @Test func everyErrorIsASentence() {
        let file = URL(fileURLWithPath: "/footage/GX010042.MP4")
        let errors: [any Error] = [
            GoProImportError.noTelemetry, MP4Boxes.ReadError.notAnMP4(file), MP4Boxes.ReadError.noTrack("gpmd", file),
            MP4Boxes.ReadError.malformed("stco past the end"),
        ]
        for error in errors {
            let text = error.localizedDescription
            #expect(!text.contains("Error") && !text.contains("error 0") && !text.contains("gpmd"), "\(text)")
            #expect(!text.contains("/footage/") && !text.contains("stco"), "\(text)")
            #expect(text.hasSuffix("."), "\(text)")
        }
    }
}
