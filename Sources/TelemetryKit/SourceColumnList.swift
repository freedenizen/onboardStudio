import Foundation

/// The columns a file offers as an attribute's source, as the attribute window's column menu
/// lists them (#789).
///
/// A file can name two columns alike: RaceChrono's CSV export has a `speed` from the GPS, one it
/// calculated and one from the OBD port. A mapping names a column, and the first column of that
/// name is the one read, so the menu lists each name once and says what the others are, rather
/// than three rows that look the same and do the same.
public enum SourceColumnList {
    /// Each name once, in the order the file first gives it.
    public static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// What tells a name the file gives more than one column apart, by name: "3 columns: gps,
    /// calc, obd · the first is read". Names given once are not listed.
    public static func repeats(in session: TelemetrySession) -> [String: String] {
        let reported = session.importReport.columns
        let names = reported.isEmpty ? session.sourceColumns : reported.map(\.name)
        let sources = reported.isEmpty ? Array(repeating: nil, count: names.count) : reported.map(\.source)
        var byName: [String: [String?]] = [:]
        for (name, source) in zip(names, sources) { byName[name, default: []].append(source) }
        return byName.reduce(into: [:]) { described, entry in
            guard entry.value.count > 1 else { return }
            described[entry.key] = description(count: entry.value.count, sources: entry.value)
        }
    }

    /// "3 columns: gps, calc, obd · the first is read", or "2 columns · the first is read" when
    /// the file does not say where each came from.
    public static func description(count: Int, sources: [String?]) -> String {
        let named = sources.compactMap { $0.map(shortSource) }.filter { !$0.isEmpty }
        let from = named.count == sources.count ? ": " + named.joined(separator: ", ") : ""
        return "\(count) columns\(from) · the first is read"
    }

    /// A RaceChrono source without its device number: "100: gps" is "gps".
    public static func shortSource(_ source: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespaces)
        guard let colon = trimmed.firstIndex(of: ":"), trimmed[..<colon].allSatisfy(\.isNumber) else { return trimmed }
        return trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }

    /// What the menu shows beside each column: its range when the file gave it no name (#755),
    /// and what tells apart a name the file repeats.
    public static func details(in session: TelemetrySession, locale: Locale = .current) -> [String: String] {
        UnnamedChannels.ranges(in: session, locale: locale).merging(repeats(in: session)) { "\($0) · \($1)" }
    }
}
