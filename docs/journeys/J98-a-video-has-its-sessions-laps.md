# J98 A video has its session's laps
*Source: #934, #994 — a line, a circuit's sectors or a turn's name set in the Logbook did not reach a video of the session, and
set in the video it did not reach the Logbook.*

1. Make a video from a session (**New Video**), or add a data file to one. Its laps, sectors, circuit and turn names are the
   session's. Added by hand, the status line says that it was entered in the Logbook and what it used: *Recognised Sonoma
   Raceway and used the Logbook's start/finish and sectors.*
2. Choose the data file. Under **Laps** the inspector says **Laps timed by** and has **Edit in Logbook…**; **Sectors** says how
   they are split, and **Track** and **Corners** are there to read. None of the controls that set them in the video are shown.
3. **Edit in Logbook…** brings the Logbook to the front with **Start/Finish and Sectors…** open on that session
   ([J94](J94-say-what-times-a-session.md), [J96](J96-divide-a-circuits-laps.md)). After **Done** the video follows, and its
   status line says what changed. **Edit ▸ Undo** in the Logbook has the video follow back; the video's own Undo has no step of it.
4. A lap that the video names by its number, in Coaching, Compare Laps or the laps to export, is the lap driven at the same moment after that. One
   that is not there any more is the best lap, or none.
5. A session nothing times gives the video no laps. The video suggests a start/finish from the driving, for itself alone, and
   says under it that nothing times the session yet, and that **Save Start/Finish, Sectors and Corner Names for This Track**
   keeps what is set here for the circuit ([J100](J100-save-a-videos-line-for-its-circuit.md)). When a line is placed in the
   Logbook, or saved for the circuit, the video has that one.
6. Runs are placed in the video as before ([J65](J65-time-an-autocross-in-runs.md)), and the session has them. A video in which another
   session's lap is the reference draws that lap as the Logbook times it.
7. A video saved with an earlier version opens as it was, with its own controls, and follows nothing until it is asked to
   ([J99](J99-an-old-video-takes-its-sessions-laps.md)).

Tests: `VideoLapsFollowUITests` (New Video in step 1, steps 2 and 3 without Undo, and step 5). Model: `LapNumbersTests`
(step 4), `RunAgreementsTests` (step 6: which way runs go, and Undo), `VideoLapFollowingTests`,
`VideoLapsReadingTests`, `FileSectorsTests`, `ChosenSectorsTests`, `Schema21ProjectTests` (step 7).
