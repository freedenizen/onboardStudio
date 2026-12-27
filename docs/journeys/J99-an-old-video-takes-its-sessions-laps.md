# J99 An old video takes its session's laps
*Source: #934, #1014 — a video from before J98 kept laps and sectors of its own, with no way to the session's but making it anew;
and opening one with runs in it wrote its start and finish over the session's.*

1. Open a video saved with an earlier version. It is as it was left, and so is its session in the Logbook.
2. Choose the data file. Under **Laps**, below the controls that set them in the video, is **Use the Logbook's Laps and
   Sectors…**, when the Logbook has a session from this very file and says what times it. A file relinked to another and back
   again has it too; another app's export of the session has not.
3. Choose it. The file is read both ways, and an alert says what the video would show otherwise, a sentence for each: the laps
   and the best one, a start and finish of runs that go, what was recorded after a pause, the numbers of the laps that the video
   names, the sectors, the circuit, the corners, the edges, the laps it is read against. When nothing would change there is no
   alert: the status line says that it follows from now on.
4. **Cancel**, and Escape, leave the video as it is. Return does nothing.
5. **Use the Logbook's** makes the file follow its session ([J98](J98-a-video-has-its-sessions-laps.md)): the inspector says
   **Laps timed by** and **Split into**, and the laps that Coaching, Compare Laps and the export name are the same ones under
   the numbers they have now.
6. **Edit ▸ Undo Use the Logbook's Laps** gives back everything the video had, in one step.
7. When the Logbook or the video was changed while the question was up, the answer does nothing, and the status line says to
   choose it again.

Tests, and what each holds:

- `LogbookLapsOfferUITests`: the offer on a video of an earlier version that has its own controls (step 2), and that the
  sectors changed in the Logbook do not reach that video before; step 3 with nothing to ask about, and with other sectors,
  whose sentence it reads; **Cancel** (step 4); the inspector of step 5; step 6 and **Edit ▸ Redo**.
- `OldVideoRunsTests`, `RunAgreementsTests`: opening the video writes no runs on its session (step 1).
- `LapsTakingTests`: the rules of step 2, given whether the file is the session's; a file that follows is offered nothing.
- `LapsQuestionReadingTests`: the question of step 3 has a line for each difference between the two readings that its
  cases reach, and none for what is the same. `LapsQuestionWordingTests`: the sentences.
- `LapsTakingReadingTests`: the laps of step 5 by number, and those the export sheet remembers; step 6 as whole projects.

Held by no test: that the offer tells the file by its bytes (step 2; `MappingQuestionTests` holds the comparing alone);
Return and Escape (step 4); that the window hands on the export sheet's memory, and forgets it on Undo (steps 5 and 6);
that Coaching, Compare Laps and the export sheet show the new numbers on screen (step 5); and step 7.
