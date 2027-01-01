# J48 Keep the day's clips with its sessions
*Source: #394 — a track day is data files and clip files; a logbook that kept only the data
sent the driver back to the camera's card every time a video was made.*

1. Choose a day in the Logbook and **Add Files…** with the camera's clips among the files (or
   drop them on the window). Each recording — GoPro chapters joined — is listed under **Clips**
   in the day's header with when it started and how long it ran, and the sheet's line says which
   session it goes with: *GX010037.MP4 — clip, 12:04–12:31, 27 min: goes with the session Sonoma,
   23 Aug 2026 at 12:04, 12 laps, best 1:56.88; lined up by the camera's clock (GoPro GPS clock)*. The
   end of the line says how the recording is lined up with the session (#928). The camera's clock (a GoPro's GPS clock, else the
   file's date) against the log's decides; a clip that overlaps no session says *no session at that
   time; assign it under Clips on the day*.
2. A clip with GPS in it and no session of its own is entered as a session too, as before, and
   then goes with that session. A recording added to a day its clock does not say, whose clock
   overlaps none of the day's sessions, goes with the day's one session that has no clip, or is
   left to assign when there are several or none (#757). One too short to hold a lap — under 30
   seconds, with no lap timed — stays a clip to assign, not a session of the day (#790).
3. The pop-up beside a clip changes whose it is, or leaves it unassigned, and shows the session
   whole, with the time it began. It names each session by its number on the day — the number in
   the table's **Session** column (#773). Once every clip has its session the list folds into its heading;
   a click on the word **Clips** opens it as the arrow does, and past a handful of clips it scrolls
   within itself, so the sessions stay in view (#758). A session's detail lists its clips under
   **Clips**, each with how it was lined up and **Line Up…** to correct it (J4, #929).
4. **New Video** on a session starts a video with its clips and its data file, laid out with
   the template the last New Video used (Classic Dash to begin with); the arrow on the button
   offers every template, or a blank video. The toolbar's **New Video** menu makes the same
   video while the session is selected, and names the session. The clips and the data are lined up
   as the Logbook has them, and follow it from then on (J4, #930). With a file of a recording not
   where the Logbook has it, the files after it are at their own moments all the same, the video
   is black where the missing one was, and the status line names it: *Left out GX020037.MP4, which
   is not where the Logbook has it: the video is black there.* (#1089)
5. A logbook exported as files lists the clips by path; the clips are not copied.

Tests: `LogbookClipsUITests.testAClipIsAssignedAndANewProjectHasVideoAndData`,
`MissingClipUITests.testANewVideoNamesTheFileItWasMadeWithout`,
`LogbookClipsUITests.testTheClipsHeadingOpensTheListAndTheSessionsStayInView`. Model:
`ClipMatcherTests`, `SessionNumberTests`, `TrackDayImportTests.aClipGoesOnTheDayAndIsMatchedOrLeftToAssign`,
`AddFilesSheetTests`, `ClipLineUpRecordTests`, `ClipPlacementTests`, `ClipPlacingTests`,
`MissingChapterTests`, `MissingClipFileTests`, `LeftOutFilesTests`.
