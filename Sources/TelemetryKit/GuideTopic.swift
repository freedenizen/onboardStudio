import Foundation

/// A heading of the user guide that a help button in the app opens (#839). The app opens the guide
/// at a heading only through one of these, never a string, so the tests can check every one against
/// the guide: the heading is there, and the `<!-- help-topic -->` mark above it gives it a page of
/// its own in the help book. It lives here, below the app, only so that the tests can reach it.
public enum GuideTopic: String, CaseIterable, Sendable {
    /// *Best lap, optimal lap and fastest rolling lap*, where the three are first met, in the
    /// chapter on the Logbook: the **?** beside a session's best lap (#761).
    case lapTerms = "best-lap-optimal-lap-and-fastest-rolling-lap"
    /// *Start/finish and sectors*: the **?** in the Logbook's sheet of that name (#934).
    case startFinish = "startfinish-and-sectors"
    /// *With Gyroflow*: **How to Install Gyroflow** in the Stabilisation inspector.
    case gyroflow = "with-gyroflow"
    /// *Attributes: what your channels mean*: the **?** at the foot of the Attributes window (#932).
    case attributes = "attributes-what-your-channels-mean"
    /// *Channels with no names*: the **?** above the rows of the attribute window (#755).
    case channelsWithNoNames = "channels-with-no-names"

    /// *Smoothing, resampling and calculated fields*: the **?** at the foot of the Attributes window's
    /// Processing view (#935).
    case processing = "smoothing-resampling-and-calculated-fields"
    /// *A session's other loggers*: the **?** in the sheet that lines one up by hand (#936).
    case sessionLoggers = "a-sessions-other-loggers"

    /// The heading's anchor, as GitHub makes it: the fragment of the guide's page on the web, which
    /// is what the app opens when it runs without its help book (`swift run`).
    public var anchor: String { rawValue }

    /// The anchor Help Viewer is asked for: that of the heading's own page in the help book, which
    /// `Scripts/make-help-book.py` writes for a marked heading. Help Viewer opens the page an anchor
    /// is in at its top and does not scroll to the anchor, so the chapter's anchor would open the
    /// top of the chapter.
    public var helpBookAnchor: String { "topic-" + rawValue }
}
