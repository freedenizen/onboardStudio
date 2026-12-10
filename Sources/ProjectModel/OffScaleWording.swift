import Foundation
import TelemetryKit

/// What is said of a dial or a bar that reads past its own scale for much of its session (#789):
/// in its inspector, and in the editor's next step before Export.
public enum OffScaleWording {
    /// The inspector's sentence: "This dial reads RPM from canbus_66569, which runs from 0 to
    /// 12,937: above its scale of 0 to 8,000 for 23% of the session. If that column is not the
    /// RPM, choose another in Map Attributes, or change the scale below."
    ///
    /// `noun` is "dial" or "bar"; `attribute` is what the object reads, as the attribute table
    /// names it ("RPM"); `column` is the data file's column, when that is a name of its own.
    public static func inspector(
        noun: String, attribute: String, column: String?, excursion: ScaleExcursion, scale: ClosedRange<Double>,
        thresholds: ScaleExcursion.Thresholds = ScaleExcursion.Thresholds(), locale: Locale = .current
    ) -> String {
        let source = column.map { "\(attribute) from \($0)" } ?? attribute
        let range = "\(number(excursion.lowest, locale)) to \(number(excursion.highest, locale))"
        let ends = "\(number(scale.lowerBound, locale)) to \(number(scale.upperBound, locale))"
        let above = excursion.isAbove(thresholds)
        let below = excursion.isBelow(thresholds)
        let what = column == nil ? "that" : "that column"
        // At rest where it never rests (#817): "at the bottom of its scale (0) for 64% of the time
        // the car is moving".
        let resting =
            excursion.isAtLowestWhileMoving(thresholds)
            ? "at the bottom of its scale (\(number(scale.lowerBound, locale))) for "
                + "\(percent(excursion.shareAtLowestWhileMoving ?? 0, locale)) of the time the car is moving"
            : nil
        guard above || below else {
            return "This \(noun) reads \(source), which runs from \(range): \(resting ?? "on its scale"). "
                + "If \(what) is not the \(attribute), choose another in Map Attributes."
        }
        let place = above && below ? "outside" : above ? "above" : "below"
        let share = (above ? excursion.shareAbove : 0) + (below ? excursion.shareBelow : 0)
        let also = resting.map { ", and \($0)" } ?? ""
        return "This \(noun) reads \(source), which runs from \(range): \(place) its scale of \(ends) for "
            + "\(percent(share, locale)) of the session\(also). If \(what) is not the \(attribute), choose another in "
            + "Map Attributes, or change the scale below."
    }

    /// The next step's title: "Check what 1 gauge reads", "Check what 2 gauges read".
    public static func title(_ count: Int) -> String {
        count == 1 ? "Check what 1 gauge reads" : "Check what \(count) gauges read"
    }

    /// The next step's detail, short enough for three lines beside the bar's buttons (#755):
    /// "Tachometer reads past its scale for much of the session, so it may read the wrong column.
    /// Choose another in Map Attributes, or change its scale."
    ///
    /// `atLowest` is how many of them only sit at the bottom of their scales while the car moves,
    /// rather than reading past an end (#817): "Tachometer sits at the bottom of its scale while
    /// the car moves, so it may read the wrong column. Choose another in Map Attributes."
    public static func detail(_ labels: [String], atLowest: Int = 0) -> String {
        let shown = Array(labels.prefix(3))
        let rest = labels.count - shown.count
        let names = ListFormatter.localizedString(byJoining: rest > 0 ? shown + ["\(rest) more"] : shown)
        if atLowest > 0, atLowest >= labels.count {
            if labels.count == 1 {
                return "\(names) sits at the bottom of its scale while the car moves, so it may read the wrong "
                    + "column. Choose another in Map Attributes."
            }
            return "\(names) sit at the bottom of their scales while the car moves, so they may read the wrong "
                + "columns. Choose others in Map Attributes."
        }
        if atLowest > 0 {
            return "\(names) read past their scales, or sit at the bottom of them while the car moves, so they may "
                + "read the wrong columns. Choose others in Map Attributes, or change their scales."
        }
        if labels.count == 1 {
            return "\(names) reads past its scale for much of the session, so it may read the wrong column. "
                + "Choose another in Map Attributes, or change its scale."
        }
        return "\(names) read past their scales for much of the session, so they may read the wrong columns. "
            + "Choose others in Map Attributes, or change their scales."
    }

    private static func number(_ value: Double, _ locale: Locale) -> String {
        value.formatted(FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).locale(locale))
    }

    private static func percent(_ share: Double, _ locale: Locale) -> String {
        share.formatted(FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0)).locale(locale))
    }
}
