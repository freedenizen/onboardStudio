import Testing

@testable import Importers

/// Where the app says a file is not one it reads, it says which ones it does (#820), from the
/// importers themselves, so a new importer is named without anyone remembering to.
@Suite("The formats the app reads, by name (#820)")
struct ReadableFormatsTests {
    @Test func everyImporterIsNamedOnceInTheOrderTheyAreTried() {
        let names = FormatDetector.formatNames
        #expect(names.count == FormatDetector.importers.count)
        #expect(Set(names).count == names.count)
        #expect(names == FormatDetector.importers.map { type(of: $0).formatName })
        #expect(names.contains("RaceChrono Pro CSV v3"))
    }

    @Test func theFullAccountNamesEveryFormat() {
        let full = FormatDetector.formatsInFull
        #expect(full.hasPrefix("It reads RaceRender CSV, RaceChrono Pro CSV v3, RaceChrono .rcz, "))
        for name in FormatDetector.formatNames { #expect(full.contains(name), "\(name)") }
        // The generic reader names the apps its profiles know.
        #expect(full.hasSuffix(" and CSV with a time column, as from Harry's LapTimer, AIM or MoTeC i2."))
    }

    @Test func theBriefAccountNamesTheFirstAndCountsTheRest() {
        let rest = FormatDetector.importers.count - 3
        #expect(
            FormatDetector.formatsInBrief()
                == "it reads RaceRender CSV, RaceChrono Pro CSV v3, RaceChrono .rcz and \(rest) more")
        #expect(FormatDetector.formatsInBrief(shown: 99).hasPrefix("it reads RaceRender CSV, "))
        #expect(!FormatDetector.formatsInBrief(shown: 99).contains("more"))
    }

    /// A format whose display name is what a driver calls it keeps it.
    @Test func aFormatNameDefaultsToTheDisplayName() {
        #expect(GPXImporter.formatName == GPXImporter.displayName)
        #expect(VBOImporter.formatName == "Racelogic VBO")
    }
}
