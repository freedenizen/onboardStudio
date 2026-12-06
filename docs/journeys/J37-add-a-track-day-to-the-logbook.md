# J37 Add a track day to the logbook
*Source: #345, #346 — a track day is five to eight files and a season twenty of those; nobody adds a
hundred files one project at a time, so a logbook that only filled that way would stay empty.*

1. **File ▸ Add Files to Logbook…**, choose the day's telemetry files and camera clips, or
   the folders they are in.
2. The sheet reads them one by one and says what happened to each: *added: Sonoma, 12 laps, best
   1:56.88*; *already in the logbook as …*; *the same session as session_v3.csv, already in the
   logbook: …*; *not a data file this app reads*; *no position or laps in it*. The circuit is
   recognised, the date read from the file, the car taken from your last session at that circuit.
   While they are read the sheet's button is **Continue in Background** (#664): the sheet goes, a
   bar at the foot of the Logbook's sessions says which file of how many, and the sheet comes back
   by itself with the report. **Stop**, on the sheet and in the bar, ends the reading after the
   file in hand; the report says how many of the files were read (#757), and that adding the same
   files again adds the rest (#793). While the first files go
   into an empty logbook, its list says they are being read, not *No Track Days Yet*.
   A file dated away from the rest — a camera whose clock was wrong — is not filed on a track day
   of its own unasked (#655): the sheet stops and asks, naming the file and listing it first,
   **Add to That Day** (Return), **Put on Its Own Day** or **Leave It Out** (Escape). A recording
   added to that day whose clock matches none of its sessions goes with the day's one session that
   has no video (#757).
   A damaged file says so in words, and to export it again from the logger (#757).
3. **Done**. The status bar says how many sessions were added. The same files added again are
   skipped, whatever they are called now — and so is a session in a second export format (a
   RaceChrono CSV beside its `.rcz`, or v2 beside v3): one drive is one session (#465). A folder
   added again says *Nothing new was added*, with what was there already (#757).
4. From the command line: `onboard logbook add <files or folders> --car Miata` and
   `onboard logbook list`.

Tests: `TrackDayUITests.testAFolderOfSessionsIsEnteredAndReportedPerFile`,
`testFilesGoOnBeingReadInTheBackgroundAndTheReportComesBack`,
`testAReadingIsStoppedAndTheReportSaysSo` and `testAFolderAddedAgainIsSaidToBeThereAlready`;
`TrackDayCreateUITests.testAFileDatedAwayFromTheRestIsAskedAboutWithNoDayChosen`. Model:
`TrackDayLoneDatesTests`, `TrackDayImportActivityTests`, `AddFilesSheetTests`,
`TrackDayImportSummaryTests`, `ImportErrorWordsTests`,
`TrackDayImportTests` (`theSameSessionInASecondFormatIsNotAddedAgain` among them),
`LogbookSameSessionTests`, `LogbookTests`.
