import Foundation

/// Who a track definition is owed to, when more than one had a part in it (#934): "LapViz, MIT; Someone".
enum TrackCredit {
    private static func names(_ credit: String?) -> [String] {
        (credit ?? "").split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func credit(_ names: [String]) -> String? { names.isEmpty ? nil : names.joined(separator: "; ") }

    static func areSame(_ one: String?, _ other: String?) -> Bool { Set(names(one)) == Set(names(other)) }

    /// Both, each named once, with `credit` as it is where `added` says nothing more.
    static func joined(_ credit: String?, _ added: String?) -> String? {
        let (known, more) = (names(credit), leaving(out: credit, of: added))
        return more == nil ? credit : self.credit(known + names(more))
    }

    /// Those of `credit` that `known` does not name.
    static func leaving(out known: String?, of credit: String?) -> String? {
        let known = names(known)
        var more: [String] = []
        for name in names(credit) where !known.contains(name) && !more.contains(name) { more.append(name) }
        return self.credit(more)
    }
}
