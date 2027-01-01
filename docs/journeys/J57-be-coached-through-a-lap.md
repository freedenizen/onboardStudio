# J57 Be coached through a lap
*Source: #458 — the Coaching window laid everything out at once: pickers, three cards cut off at a
line, a plan, a table of every corner and a detail pane. A driver who wanted to be taken through
the session had to assemble it from the parts.*

1. **Session ▸ Coach…** (⌃⌘C) from a video, or **Coach…** on a session in the Logbook. The window opens on
   the walkthrough: **The Lap** says, in a sentence, how far behind the lap finished and against
   what; **Change…** chooses the lap, what it is compared with and how the two are lined up.
2. **Next** (Return): the biggest loss first, one corner per step — *Turn 4 · 1 of 3* — with what
   happened, the whole of what to try, the corner on the map with both lines and a scale bar — on the
   road between the circuit's edges, where it has them (#918) — the
   speed through it with its axes — speed in the app's unit, distance from the apex in feet or
   metres (#760) — and where the time went phase by phase. **Watch** plays the corner in the window — this lap's, then the compared
   lap's when it was filmed — from the video's picture, or from the Logbook from the day's clips;
   with no clip of the corner it says so (#516), and with one whose file is not where it was it says that, and
   **Try Again** looks for it once the file is back (#1016); with a recording in several files of which a later one is
   missing it plays what the others have of the corner and names the missing one (#1086), and of which one cannot be
   read, it says that. **Try this next time** is on; turn it off for a corner you will leave.
   **Back** (⌘[) goes a step back and keeps what was chosen.
3. After the third corner, the **Plan for Next Time**: the chosen corners as experiments in the analysis's own
   words, editable. **Save Plan** keeps it for the circuit — there when preparing to go back and on
   the Season page — in place of the one that was there, and undoably (#937). It needs no
   video; where the circuit is not known the page says so and where to choose it, and there is no plan to save.
   Saved, the page says the walk is over and where the plan is now, and **Start Over** takes the
   place of **Save Plan**, back to **The Lap**; editing a note brings **Save Plan** back (#760), and so does **Undo**,
   with the plan the circuit has shown below yours (#937).
4. **All Corners**, in the toolbar, is the whole analysis at once (J33); the window opens next time
   on whichever was used last. **Coach…** or **Compare With** from the Logbook starts the walk at
   **The Lap** again, wherever it was left (#760).

Tests: `CoachingWalkthroughUITests.testTheLapItsCornersAndAPlanOneStepAtATime`,
`CoachingWalkthroughUITests.testASessionIsWalkedThroughWithNoProjectOpen`,
`CoachingFromLogbookUITests.testCoachAndCompareWithStartTheWalkAtTheLap`,
`MissingClipUITests.testAClipWhoseFileIsGoneIsSaidToBeMissing`,
`MissingClipUITests.testACornerInAMissingFileOfARecordingNamesTheFile`. Model:
`CoachingWalkthroughTests`, `CoachingHeadlineTests`, `CornerSpeedTraceTests`, `DistanceTicksTests`,
`CornerFootageTests`, `RecordingAssetTests`, `MissingChapterTests`. Watch playing real footage
is checked by hand: the fixtures' clips are seconds long and reach no corner.
