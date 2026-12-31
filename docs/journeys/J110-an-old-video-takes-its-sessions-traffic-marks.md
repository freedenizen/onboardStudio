# J110 An old video takes its session's traffic marks

*Source: #937 — the corners marked as traffic or a flag were kept in the video, or with the session, by how Coaching had been
opened. Now they are the session's, and a new video follows them. A video saved before keeps the marks it had, so a corner
marked on its session would change nothing in it and say nothing.*

1. Open a video that an earlier version saved, and **Session ▸ Coach…**. Choose a corner: under its mark Coaching says that the
   open video has traffic marks of its own. With nothing marked in either, or the same in both, the video asks nothing.
2. Mark the corner **Held Up by Traffic**. Above the video's preview a bar reads *This video's traffic marks are not its
   session's*, and says how many corners each has.
3. **Use the Session's**. The bar goes, and the video leaves that corner out and follows the session from then on. **Edit ▸ Undo
   Use the Session's Marks** gives it its own again, and the bar does not come back.
4. Where the video has marks and the session none, or others, the bar has **Save to the Session**. The session has the video's
   marks in place of its own, Coaching shows them, and the picture does not change. **Edit ▸ Undo Save Traffic Marks** in the
   Logbook gives the session back what it had.
5. The bar's **✕** (*Keep This Video's Marks*) leaves both as they are, and once the video is saved it is not asked again. To
   change over later, use the same two buttons under the corner's mark in Coaching, or select a Corner Callout and use those
   under **Compared With**.

A video that also asks about its data's processing (J103), its line-up (J107) or its plan (J108) asks that first.

Tests: `TrafficQuestionUITests` for steps 1, 2 and 5, and for the first half of 4. Steps 3 and 4: `VideoComparisonTests`. What is
asked: `TrafficQuestionTests`.
