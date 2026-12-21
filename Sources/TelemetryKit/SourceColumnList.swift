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

    /// What the menu shows beside each column: its range when the file gave it no name (#755), what
    /// its number says of it (#921), and what tells apart a name the file repeats.
    public static func details(in session: TelemetrySession, locale: Locale = .current) -> [String: String] {
        UnnamedChannels.ranges(in: session, locale: locale)
            .merging(UnnamedChannels.numberDetails(in: session)) { "\($0) · \($1)" }
            .merging(repeats(in: session)) { "\($0) · \($1)" }
    }

    /// The columns a typed text leaves, as the column menu and the suggestions under the field
    /// both list them (#789): the attribute's likely columns first, best first, then the rest in
    /// the file's order. Matching anywhere in the name, not just at its start: a user looking for
    /// brake pressure types "brake", and the column is called `canbus:front_brake_pressure`.
    public struct Matches: Equatable, Sendable {
        /// The likely columns the text leaves, best first.
        public var likely: [String]
        /// Every other column the text leaves, in the file's order.
        public var others: [String]

        /// The likely first, then the rest.
        public var all: [String] { likely + others }
    }

    /// The columns `typed` leaves of `columns`, the `likely` ones first in their own order.
    ///
    /// Text that only repeats the `mapped` column narrows nothing: the field shows the column in
    /// use, and filtering by it left the menu listing that column alone, so a wrong pick could not
    /// be swapped for another from the menu (#789).
    public static func matches(_ columns: [String], typed: String, mapped: String? = nil, likely: [String])
        -> Matches
    {
        let filter = typed == mapped ? "" : typed
        let matching = filter.isEmpty ? columns : columns.filter { $0.localizedCaseInsensitiveContains(filter) }
        let left = Set(matching)
        let first = unique(likely.filter(left.contains))
        let shown = Set(first)
        return Matches(likely: first, others: matching.filter { !shown.contains($0) })
    }

    /// What a suggestion under the field adds for a likely column, where no header says it:
    /// "most likely the RPM" for the best of those left, "likely the RPM" for the others, and
    /// nothing for a column that is not likely.
    public static func likelyHint(for column: String, among likely: [String], attribute: String) -> String? {
        guard let index = likely.firstIndex(of: column) else { return nil }
        return index == 0 ? "most likely the \(attribute)" : "likely the \(attribute)"
    }
}
