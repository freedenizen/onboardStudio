# J95 Give a circuit its start/finish line, or move it
*Source: #934 — a circuit's line could only be saved from a video, and the sessions already in the Logbook kept the laps
of the line before.*

1. In the Logbook, choose a circuit in the sidebar. Its card says whether a start/finish line is kept, and how the laps
   are split ([J96](J96-divide-a-circuits-laps.md)): *No start/finish line yet; sectors: 3, of equal length.*
2. **Start/Finish and Sectors…** beside it opens the sheet on a session there, with **The Circuit's Line** chosen if that
   times one or if one has no laps. Place the line as in [J94](J94-say-what-times-a-session.md), or drag the one there is.
3. The foot says what happens to this session, and to the others: *Also times 4 other sessions here again; 5 keep their
   file's laps; 1 keeps its laps, as its file is not there.* If a goal or the plan is on a numbered turn, it says that
   the turns keep their numbers.
4. **Done** times this session and closes the sheet. The others are read while you go on working: the bar at the foot of
   the list says *Timing 3 of 5 sessions at Sonoma Raceway again…*, with **Stop**.
5. If a best lap changed, or a session could not be read, the bar says how many, with **Show**, **Undo** and a button
   that takes it away. After that **Undo**, **Edit ▸ Undo Put Back Start/Finish** moves the line again.
6. **Edit ▸ Undo Change Start/Finish** puts back the line and the laps of every session, while they are being read or
   after. What you wrote on a session meanwhile stays.
7. The same from a session: open the sheet on one its circuit's line times and move the line. For a session with a line
   of its own, **Use This Line for the Circuit** gives the circuit that one.
8. A session left with the laps of the line before, without laps, or with other sectors than the circuit's, is counted
   above the list. **Time Them Again** (**Time It Again** for one) brings those timed by the line before up to the one
   there is now; where none of them has laps the button is **Time Them** or **Time It**. **Read Sectors Again** splits
   the laps as the circuit is split now. One that the line gave no laps is not offered again until the line is another.
9. If something cannot be undone, or redone, as the disk is full, the bar says so with **Try Again**, over whatever else
   it is saying. Where it says that nothing was undone, or redone, nothing has changed, and the step is still in the Edit
   menu, also after the bar is dismissed. Where it says that a session kept laps that were undone, the rest was undone:
   that session was being read meanwhile, and **Try Again** puts its laps back.

To take the line from a file, or go back to the app's, see [J97](J97-hand-on-a-circuits-definition.md).

Tests: `CircuitTimingUITests`. Model: `CircuitRetimingTests`, `CircuitRetimerTests` (its bar in `CircuitBarTests.swift`), `RetimedSessionsTests`,
`StartFinishEditorCircuitTests`, `TurnPinsTests`.
