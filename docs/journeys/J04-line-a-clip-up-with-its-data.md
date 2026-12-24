# J4 Line a clip up with its data
*Source: RaceRender Sync Tool and Data Sync Wizard; DashWare synchronisation tab; RaceChrono
"Adjusting video synchronisation". In the Logbook since #929, so that one line-up serves coaching,
the analysis and the day; before that it was done in a video.*

1. In the **Logbook**, select a session. Under **Clips** in its detail each clip says how it was
   lined up: by the camera's clock (which one), by the file's date, by its sound and movement, by
   hand, or not yet.
2. Choose **Line Up…** beside a clip, or **Session ▸ Line Up Clip with Data…**. The session's laps open
   under **Analysis**, on laps the clip shows, with the controls **under the picture**, not over it:
   the traces and the map stay in view and in use.
3. Click a trace at a braking point and compare the picture. Press **Earlier** or **Later** by **1 s**,
   **0.1 s** or **1 Frame** (the clip's own frame rate). Each press applies at once and is its own undo
   step, so the loop is nudge, look at the picture, nudge again. The clip then reads *Lined up by hand*.
   **Session ▸ Clip Line-Up** has the same steps in the menu bar.
4. A clip nothing has placed starts with **Place at Session Start**. **Match Sound and Movement**
   lines it up from its sound or its picture and says how good the match is, a weak one with a
   warning.
5. **Clear Line-Up** goes back to what placed the clip before, such as the camera's clock.
6. A session with no clip says so and offers **Show the Day**, where one is given to it.

7. A video made from the session follows this line-up (#930). In the video, **Sync** (⌘Y) or **Line Up in
   Logbook…** in the clip's inspector comes here; the nudge moves the video too, and its status line says
   by how much. **Stop Following the Logbook** gives the video a line-up of its own, and **Follow the
   Logbook's Line-Up…** takes it back, asking which is right when they differ.

A video whose clip is not in the Logbook, or that stopped following, has the **Sync** panel, whose nudges
move the data or the clip.

Tests: `LineUpUITests.testAClipIsLinedUpInTheLogbook`,
`LineUpUITests.testANewVideoFollowsTheLogbooksLineUp`,
`LineUpUITests.testFollowingAgainAsksWhichLineUpIsRight`; the video's panel:
`SyncUITests.testNudgingTheVideoBeforeTheStartIsAllowedAndExplained`. Model: `ClipLineUpEditingTests`,
`ClipLineUpTests`, `ClipPlacementTests`, `ClipLineUpRecordTests`, `ClipPlacingTests`,
`TimestampSyncTests`, `MotionSyncTests`, `SeatingTests`, `SessionLayoutTests`, `LogbookFollowingTests`,
`LogbookClipLinkTests`, `FollowQuestionTests`, `FollowingRecordsTests`.
