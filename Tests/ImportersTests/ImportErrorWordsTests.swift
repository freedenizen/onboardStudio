import Foundation
import Testing

@testable import Importers

/// #757: a damaged logger file was "could not be read: The operation couldn't be completed.
/// (Importers.ImportError error 0.)" in the Logbook's report — the program's name for the fault,
/// and a number. Every error a logger's file can raise says what is wrong in the driver's words.
@Suite("Import errors in the driver's words (#757)")
struct ImportErrorWordsTests {
    static let everyCase: [ImportError] = [
        .unreadableText, .unrecognisedFormat, .missingHeader("column names"), .missingColumn("Time"), .noData,
        .malformed("truncated data message"),
    ]

    func isPlain(_ text: String) -> Bool {
        !text.contains("Error") && !text.contains("error 0") && !text.contains("operation couldn")
            && text.first?.isUppercase == true && text.hasSuffix(".")
    }

    @Test func everyImportErrorIsASentence() {
        for error in Self.everyCase {
            let text = error.localizedDescription
            #expect(isPlain(text), "\(text)")
            #expect(text == error.errorDescription)
            // Nothing a reader of the code wrote for itself — "truncated data message" — reaches it.
            #expect(!text.contains("truncated data message") && !text.contains("column names"), "\(text)")
        }
        #expect(
            ImportError.malformed("truncated data message").localizedDescription
                == "It is damaged or cut short; export it again from the logger.")
        // And which ones it does (#820).
        #expect(
            ImportError.unrecognisedFormat.localizedDescription
                == "It is not a data file this app reads. \(FormatDetector.formatsInFull)")
        #expect(ImportError.missingColumn("Time").localizedDescription.contains("no Time column"))
    }

    /// The reader's own account is left as it was, for the log and the command line.
    @Test func theDescriptionIsAsItWas() {
        #expect(ImportError.missingColumn("Time").description == "Required column not found: Time.")
        #expect(ImportError.malformed("x").description == "Malformed file: x.")
        #expect(ImportError.noData.description == "The file contains no data rows.")
    }

    @Test func aDamagedArchiveIsToldPlainlyToo() {
        for failure: ZipArchive.Failure in [.notAZip, .truncated, .unsupportedCompression(99), .corrupt("bad crc")] {
            #expect(isPlain(failure.localizedDescription), "\(failure.localizedDescription)")
            #expect(!failure.localizedDescription.contains("crc"))
        }
    }

    @Test func aTruncatedFileReadsPlainly() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "truncated-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A FIT file cut off inside its header.
        let fit = folder.appending(path: "ride.fit")
        try Data([14, 0x10, 0, 0]).write(to: fit)
        #expect {
            try FITImporter().importFile(at: fit)
        } throws: { error in
            isPlain(error.localizedDescription)
        }
    }
}
