# J97 Hand on a circuit's track definition, or take one from a file
*Source: #934 — a circuit's line, sectors and turns could be exported and imported only in a video, and the Logbook's sessions
did not follow.*

1. In the Logbook, choose a circuit. The **More** button (three dots) on its card has **Export Track Definition…**,
   **Import Track Definition…** and **Use the Built-In Line and Sectors**, or **Remove Start/Finish and Sectors** where the app
   came with none. The **File** menu has the same, named for the circuit, and dimmed with no circuit's card showing.
2. **Export** asks where to write the file. The line over the sessions says it is done, and says so if the edges were left out
   because they were measured on a company's picture. The plan is never in it.
3. **Import** asks for a file. If its line or sectors time or split any session again, a question says how many: *Times 2 sessions
   here; 1 keeps its file's laps.* **Import** does it and **Cancel** does not. If they reach none, it is done at once.
4. A file for another circuit, or for another configuration, always asks: it names the circuit the file is for and says that the
   one chosen stays as it is. Return is **Cancel** there. A file for a place the app does not know is refused in words, and so is
   one with nothing in it that is not so already, or that asks for more than 12 sectors. One whose configuration is only written
   another way (*club-course*) is for the one chosen.
5. What the file has none of stays: turns, edges, and always the driver's plan.
6. **Use the Built-In Line and Sectors** and **Remove Start/Finish and Sectors** leave turns, edges and the plan. The first asks
   in the same way. **Remove** always asks, is marked as taking something away, and Return is **Cancel** there too. After it the sessions keep the laps
   the line gave them, and the sheet on one of them says that the circuit has no line now.
7. **Edit ▸ Undo Import Track Definition** (or *Undo Use the Built-In Line and Sectors*, *Undo Remove Start/Finish and Sectors*)
   puts back the definition and every session. A part changed since, such as a turn renamed, stays as it is now.
8. A file added with no laps has **Set Start/Finish…** beside it in the import report, which closes the report and opens
   [the sheet](J94-say-what-times-a-session.md) on it, ready to place the circuit's line where the circuit has none
   yet. Where it has one, which gave this session no laps, or where the app does not know the circuit, it is the session's own.
   A file with no positions has no map to place one on, and no button.
9. A video whose file has laps of its own has the same three in its inspector
   ([J100](J100-save-a-videos-line-for-its-circuit.md)).

Tests: `CircuitDefinitionUITests`. The fixture day's circuit came with no line, so **Use the Built-In Line and Sectors**
(steps 1 and 6) is held by `theBuiltInLineAndSectorsLeaveTheTurns` and `theCardGoesBackToWhatCameWithTheAppElseToNothing`, and
the question about a file for elsewhere (step 4) by `aFileForAnotherCircuitOrConfigurationIsToldFromOneForThis` and
`returnTakesNothingAway`. Model: `CircuitRetimerTests` (in `CircuitDefinitionTests.swift`), `CircuitDefinitionFileTests`,
`TrackLibraryOverlayTests`.
