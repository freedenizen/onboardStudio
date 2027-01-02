# J111 Time a session in runs in the Logbook

*Source: #1021 — the start and the finish of an autocross, a hill climb or a stage could only be set in a video, whose session
then followed.*

1. In the Logbook, choose a session of an autocross whose logger recorded no gates, and **Start/Finish and Sectors…** under
   **Laps timed by**, in the **Session** menu or in the session's right-click menu.
2. Choose **Runs** beside the sheet's title. A start and a finish are placed where the driving suggests them, and the foot of the
   sheet says what they give: *This session: No whole laps → 3 runs, best 0:52.00. Run 3 is a DNF.* Where no run sets off from a
   standstill, the sheet says so, and a click on the track places the start and the next one the finish.
3. Move one: drag it, or click it and use the arrow keys, or put the dot where it belongs and choose **Place Start Here** or **Place
   Finish Here**. The words at the foot go with it. Where no run goes from the one to the other they say so, and **Done** cannot
   be pressed.
4. **Edit ▸ Undo** takes back one change at a time while the sheet is open. **Cancel** leaves the session as it was.
5. **Done** reads the file with the lines. The session lists its runs, on a course, and says **Runs timed by** *A start and a finish
   of its own*. A video that follows it has the same lines. **Edit ▸ Undo Time in Runs** has it as it was.
6. Open the sheet again and move the finish: each run keeps its cones, and the course keeps its name while no other session is on
   it. Where a run with cones or a DNF would be gone, the foot of the sheet says how many would be lost.
   **Edit ▸ Undo Change Start and Finish** takes that back.
7. Choose **Laps** to have the session timed in laps: by its file's laps, else its circuit's line, else by what you choose.
   **Edit ▸ Undo Time in Laps** has its runs back, with their course and their cones.
8. A session in laps whose file recorded a start and a finish gate opens on **Laps**, as it is timed. Choosing **Runs** puts
   both lines on those gates.

Tests: `LogbookRunsUITests` for steps 1, 2 and 5, for the keyboard and the words of 3, and for 4. Model: `StartFinishEditorRunsTests`, `RunTimingTests`,
`TimedRunsTests`. `RunsInSheetTests` holds that Done changes nothing until something has been changed.

Held by no test: a line dragged with the pointer and how the two look on the map, the clip's picture of either, and steps 6 to 8
in the window; what they do is held.
