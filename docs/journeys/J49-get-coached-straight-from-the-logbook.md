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
   do from a video, and the walkthrough's plan is kept for the circuit with no video (#458).
   What needs a picture or a video — Show Me moving a playhead, Compare in Video — is not
   there; in its place, **Make a Video** opens a video from the session (its data file, its
   clips, the last template used) and the window follows it.
3. **File ▸ Export Coaching Sheet as PDF…** and **as Markdown…** write the sheet from the window
   as they do from a video; the window's footer says where it went.
4. **Video ▸ Coaching…** (⌃⌘C) from an open video brings the window back to that video.
5. With a video on the session already open — made with New Video a moment ago, say —
   **Coach…** in the Logbook opens the window on that video, with the plan, Show Me on the
   picture and Compare in Video, and the video comes forward behind it. A Coaching window that
   was reading the session before the video opened says the video is open and offers **Use
   the Open Video** in place of Make a Video. Neither makes a second video (#462).

Tests: `CoachingFromLogbookUITests.testASessionIsCoachedWithNoProjectOpen`,
`testCoachFindsTheProjectOpenOnTheSession`, `testMakeAProjectFollowsTheProjectAlreadyOpen`,
`testCoachAndCompareWithStartTheWalkAtTheLap`. Model:
`CoachingSettingsTests` (the choices on an entry), `LogbookTests`, `LogbookLinkTests` (which
video is a session's).
