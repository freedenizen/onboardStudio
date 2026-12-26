# J94 Say what times a session's laps
*Source: #934 — the start/finish line of a session in the Logbook could only be set in a video, and #983: a session moved
to another configuration kept the laps of the line it had left.*

1. In the Logbook, choose a session. **Laps timed by**, in its detail, says what its lap times come from: *The file's
   laps*, *The circuit's line (Sonoma Raceway — Club Course)* or *A line of its own*.
2. **Start/Finish and Sectors…** under it, in the **Session** menu or in the session's right-click menu opens the sheet:
   the whole drive from above, the best lap over it, and where its sectors begin.
3. Click the track where the line should be; or move the dot with the slider and choose **Place Start/Finish Here**; or
   choose **Suggest from the Data**. With the file's laps chosen, or nothing, a line you place is the circuit's if the
   circuit has none yet ([J95](J95-move-a-circuits-line.md)). If it has one, or the session's configuration goes by the
   usual layout's, the line is this session's own, and the other sessions there stay as they are. The sheet says which
   it will be, and the choice above which it became.
4. Drag the line to move it and an end to turn it, or use the arrow keys. The foot of the sheet says which laps the
   session has, and then what it would have: *This session: 17 → 18 laps, best 1:59.00 → 1:58.40.* Where the car does
   not come round to the line it says so, and **Done** cannot be pressed.
5. **Edit ▸ Undo** takes back one change at a time while the sheet is open. **Cancel**, or Escape, leaves the session as
   it was.
6. **Done** takes a number still being typed under **Position**, and reads the file with the line. The lap table, the
   best lap, the sectors and the corners are of the new laps, in the open Coaching, Analysis and Replay windows
   too. **Edit ▸ Undo Change Start/Finish** has the old ones back.
7. Choose **The Circuit's Line** or **The File's Laps** to have the session timed as it was, or as the others are.
   If the circuit's line has moved since it timed the session, the sheet says so, and where it is now, and changes
   nothing by being opened:
   turn on **Use the circuit's line as it is now** to have the session timed by that.
8. Give a session its circuit's line times another **Configuration**: it is timed by that one's line, in the one step
   **Undo Change Configuration** takes back. With no line there it keeps its laps.
9. With the data file moved away, or without a position in it, the sheet says why there is nothing to place a line on.

Tests: `StartFinishUITests`. Model: `StartFinishEditorTests`, `RetimingTests`, `RetimedReferenceTests`,
`ConfigurationChoicesTests`, `LogbookReadingsTests`.
