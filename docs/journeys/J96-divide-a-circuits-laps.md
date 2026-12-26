# J96 Divide a circuit's laps into sectors
*Source: #934 — a circuit's sectors could only be set from a video, and the sessions already in the Logbook kept the ones
from before.*

1. In the Logbook, choose a session, or a circuit's card, and open **Start/Finish and Sectors…**. **Sectors** says what
   divides a lap there: **Equal Distances**, **On the Straights** or **Gates I Place**. The first two have a number of
   sectors beside them. A circuit the app does not know has none to change.
2. Choose **Gates I Place**. A gate stands where each sector began. Click the track to add one, or move the dot along the
   lap and choose **Add Gate Here**. Drag a gate to move it, or an end to turn it. The arrow keys move the one last clicked,
   ten metres with Shift, and Space goes to the next.
3. The list has each gate with the time the best lap comes to it, in that order, and **Remove**. One the lap misses says
   *Not crossed*, and divides nothing.
4. The foot says that this session's laps stay as they are, how many sectors they are split into, and what happens to the
   others: *Also splits 4 other sessions here into these sectors.* With the start/finish line moved as well, it says how
   many are timed again too ([J95](J95-move-a-circuits-line.md)).
5. **Done** closes the sheet. The sessions are read while you go on working, with the bar at the foot of the list, and
   their laps, best laps and what times them stay as they were.
6. **Edit ▸ Undo Change Sectors** puts back the circuit's sectors and those of every session. If the sectors were changed
   after the line, the bar's **Undo** of the line leaves them: the lap times go back, split into the new sectors.

Tests: `CircuitSectorsUITests`. Model: `StartFinishEditorSectorsTests`, `CircuitRetimerTests` (its sectors in
`CircuitSectorsTests.swift` and `CircuitSectorsUndoTests.swift`), `CircuitRetimingTests`, `RetimedSessionsTests`, `TrackLibraryTimingTests`.
