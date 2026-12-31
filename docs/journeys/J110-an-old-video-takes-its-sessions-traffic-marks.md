# J110 An old video takes its session's traffic marks

*Source: #937 — the corners marked as traffic or a flag were kept in the video, or with the session, by how Coaching had been
opened. Now they are the session's, and a new video follows them. A video saved before keeps the marks it had, so a corner
marked on its session would change nothing in it and say nothing.*

1. Open a video that an earlier version saved, and **Session ▸ Coach…**. Choose a corner: under its mark Coaching says that the
   open video does not follow this session's traffic marks. With nothing marked in either, or the same in both, the video asks
   nothing.
2. Mark the corner **Held Up by Traffic**. Above the video's preview a bar reads *This video's traffic marks are not its
   session's*, and says how many corners each has, and in which file where the video has several.
3. **Use the Session's**. The bar goes, and the video leaves that corner out and follows the session from then on. **Edit ▸ Undo
   Use the Session's Marks** gives it its own again, and the bar does not come back.
4. Where the video has marks and the session none, or others, the bar has **Save to the Session**. The session has the video's
   marks in place of its own, Coaching shows them, and the video follows it. The picture is as it was, unless the data file is
   split in the video: the other part then leaves those corners out too.
5. **Edit ▸ Undo Save Traffic Marks to the Session** in the video: it has its own marks again, and the session keeps what it
   took. Instead, **Edit ▸ Undo Save Traffic Marks** in the Logbook takes them off the session again, and this video, which
   follows it, with them. A corner marked in Coaching since stays marked.
6. The bar's **✕** (*Keep the Video as It Is*) leaves both as they are, and once the video is saved it is not asked again. To
   change over later, use the same two buttons under the corner's mark in Coaching, or select a Corner Callout and use those
   under **Compared With**, where the video says that it does not follow, and how many corners it has marked itself, if any.
7. Where only laps are left out in the video, the bar reads *Laps left out in this video count in its session* and offers **Save
   to the Session**. The session then leaves them out in its table too, and its best lap is found without them.

A video that also asks about its data's processing (J103), its line-up (J107) or its plan (J108) asks that first.

Tests: `TrafficQuestionUITests` for steps 1, 2 and 6, and for 4 and 5 but for the split file. Steps 3, 4, 5
and 7: `VideoComparisonTests`. What is asked: `TrafficQuestionTests`.
