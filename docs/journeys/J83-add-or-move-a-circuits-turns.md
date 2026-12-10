# J83 Add or move a circuit's turns
*Source: #794 — Name Turns… could name only the corners the laps found. A fast kink the circuit
still numbers had no row and no number, so it could not be named, and Coaching, Trends, goals and
the video's track map skipped it; a corner found in the wrong place could not be put where the
circuit has it. The driver wanted a circuit's turns to match its published map.*

1. In the Logbook, choose the circuit (or one of its configurations) under **Circuits**. On its
   card, **Name Turns…**, or **Session ▸ Name Turns…**. The map is large enough to place a turn on; **Zoom In** (or a pinch)
   brings the selected turn closer.
2. **Click the track line** where a turn is missing. While the pointer is within reach of the line,
   a dashed ring with a plus shows where the turn will go; with no ring, a click adds nothing
   (#819). A turn is added there, named after the one before it (*3* → *3a*), with a row and a
   field of its own marked **Added**. Or select a turn and
   **Add Turn**, which adds one halfway to the next.
3. **Drag a turn's marker** along the line to where the circuit puts it, or click it and move it
   with the **arrow keys** (Shift for ten times as far).
4. **Right-click** a turn you added (on the map or its field) and **Remove Turn**, or press Delete
   with it selected. **Edit ▸ Undo** takes back each add, move and removal while the sheet is open.
5. **Done**. From now on the list is the circuit's turns: every session there is measured at them —
   apex speed, time through it, brake point — and nowhere else, so a kink one lap happens to find
   is not a turn. Coaching, Trends, goals and a new project's track map use them.
6. **Edit ▸ Undo Name Turns** puts the turns back as they were, found on the laps again.

7. On a project's track map the turns' numbers stand beside the line, apart from each other, even
   for two turns close together (#819).

Tests: `TurnSettingUITests.testATurnAddedAndMovedOnTheMapIsKeptUntilUndone`. Model:
`TurnEditorTests`, `HandSetTurnsTests`, `LineReachTests`, `CornerLabelPlacementTests`. The ring is
drawn on the map's canvas, which a UI test cannot see.
