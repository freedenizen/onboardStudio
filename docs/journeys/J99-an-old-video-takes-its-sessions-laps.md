# J99 An old video takes its session's laps
*Source: #934, #1014 — a video from before J98 kept laps and sectors of its own, with no way to the session's but making it anew;
and opening one with runs in it wrote its start and finish over the session's.*

1. Open a video saved with an earlier version. It is as it was left, and so is its session in the Logbook.
2. Choose the data file. Under **Laps**, below the controls that set them in the video, is **Use the Logbook's Laps and
   Sectors…**, when the Logbook has a session from this very file and says what times it. A file relinked to another and back
   again has it too; another app's export of the session has not.
3. Choose it. The file is read both ways, and an alert says what the video would show otherwise, a sentence for each: the laps
   and the best one, the numbers of the laps that the video names, the sectors, the corners, the edges, the laps it is read
   against. When nothing would change there is no alert: the status line says that it follows from now on.
4. **Cancel**, and Escape, leave the video as it is. Return does nothing.
5. **Use the Logbook's** makes the file follow its session ([J98](J98-a-video-has-its-sessions-laps.md)): the inspector says
   **Laps timed by** and **Split into**, and the laps that Coaching, Compare Laps and the export name are the same ones under
   the numbers they have now.
6. **Edit ▸ Undo Use the Logbook's Laps** gives back everything the video had, in one step.
7. When the Logbook or the video was changed while the question was up, the answer does nothing, and the status line says to
   choose it again.

Tests: `LogbookLapsOfferUITests` (steps 1 to 6, without Return and Escape). Model: `LapsTakingTests` (step 2),
`LapsQuestionWordingTests` and `LapsTakingReadingTests` (steps 3 and 5), `OldVideoRunsTests` and `RunAgreementsTests` (step 1,
for the session).
