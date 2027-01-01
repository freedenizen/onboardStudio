# J49 Get coached straight from the logbook
*Source: #396 — the session is in the logbook with its file, laps and circuit known; opening a
video just to see where its laps lost time was a detour.*

1. Select a session in the Logbook and **Coach…**. The Coaching window opens on that session
   with no video: the lap, what it is compared with (its best, the fastest rolling lap, the
   optimal lap, any other lap, and the logbook's other sessions at the circuit — the personal
   best here, the last visit), and *Line up by position*, as from a video. The choices are kept
   with the session, so the next Coach… on it reads the same laps, though the walkthrough starts
   again at **The Lap** (#760). **Compare With** coaches the session against one of those other
   sessions in one step: on the walkthrough from its start, on **Data** with that session's lap
   ticked and drawn beside this one's.
2. The walkthrough (J57), the opportunities, the corner table and a corner's detail read as they
   do from a video, and a plan is made, changed and kept for the circuit with no video (#458, #937).
   What needs a picture — Show Me moving a playhead, Compare in Video — is not there. Beside a corner's
   detail **Make a Video** stands instead: it opens a video from the session (its data file, its clips, the last
   template used), and the window finds it and stays on the session as you had it.
3. **File ▸ Export Coaching Sheet as PDF…** and **as Markdown…** write the sheet from the window
   as they do from a video; the window's footer says where it went.
4. **Edit ▸ Undo**, with the Coaching window in front, takes back the lap, the reference and the marks one by one.
5. **Session ▸ Coach…** (⌃⌘C) from an open video opens the window on the same session, with the same choices (#937):
   they are the session's, wherever you come from.
6. With a video of the session already open — made with New Video a moment ago, say — **Coach…** in the Logbook has Show Me on
   its picture, once it has a clip (#1080), and Compare in Video, and the video comes forward behind the window. A window that was reading the session
   before the video opened finds it too. Neither makes a second video (#462).

Tests: `CoachingFromLogbookUITests.testASessionIsCoachedWithNoProjectOpen`,
`testCoachFindsTheVideoOpenOnTheSession`, `testAVideoMadeInCoachingIsItsPicture`,
`testCoachAndCompareWithStartTheWalkAtTheLap`. Model:
`VideoComparisonTests` (whose the choices are, and their Undo), `CoachingSettingsTests` (the choices on an entry), `LogbookTests`, `LogbookLinkTests` (which
video is a session's).
