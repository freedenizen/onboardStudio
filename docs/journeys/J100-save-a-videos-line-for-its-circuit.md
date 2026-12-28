# J100 Save a video's line and sectors for its circuit
*Source: #934 — saved from a video, a circuit's line and sectors left the Logbook's sessions as they were, could not be undone, and
took the circuit's turn names away when the video had none.*

1. In a video whose data file has laps of its own, such as one saved with an earlier version, set the line, the sectors or the
   turn names in the inspector.
2. Under **Track** choose **Save Start/Finish, Sectors and Corner Names for This Track**. If it times or splits sessions of the
   circuit again, a question over the video says how many, and that the videos that follow them change too. **Save** does it;
   **Cancel** does nothing. If it reaches none, it is done at once. When the circuit has all of it already, the status line says so.
3. What the video has none of stays the circuit's: turn names, sectors where the video has three equal ones, always the plan
   and the edges. A file timed in runs saves its turn names alone.
4. The status line says how far the sessions have come and what came of it. The Logbook has the same at the foot of its list,
   beginning with what was saved from a video, and there **Undo**, or **Edit ▸ Undo Save Start/Finish, Sectors and Turns**,
   puts the circuit and the sessions back. When the Logbook was closed, both are there when it opens.
5. **Import Track Definition…** in such a video gives the file to the circuit, by the Logbook's Undo, and to the video, by its
   own. Where sessions change it asks: **Import**, **For This Video Only** or **Cancel**. If none change, it is done at once for
   both. For another circuit it always asks, and says that the video's file is moved there, as both **Import** and **For
   This Video Only** do. For a place the app does not know it is for this video only, and so says.
6. **Use the Built-In Line and Sectors**, or **Remove Start/Finish and Sectors**, does what it does on the circuit's card
   ([J97](J97-hand-on-a-circuits-definition.md)).
7. A file that has its laps from its session has none of these, but for **Export Track Definition…**. One whose session nothing
   times yet has **Save…** where the app knows the circuit, and where it does not, **Import…** for the video alone. A file that
   began to follow while a question or a panel was up is not written from: the status line says to choose it again.

Tests, and what each holds:

- `VideoLapsFollowUITests.testAVideoSavesItsSectorsForTheCircuitAndTheLogbookUndoesIt`: the question of step 2 with the sessions
  it names and that the videos follow, **Cancel** and **Save**; the Logbook's line and its **Undo** by name; the circuit's card before and after ⌘Z; and that
  a video that follows has no **Save…**. `testAVideoTakesTheLineOnceItsSessionHasOne`: that a video whose session nothing times
  yet says how to keep what is set in it (step 7).
- `VideoCircuitRightsTests`: who may do what in step 7, and that the answer changes when the session comes to be timed.
- `CircuitRetimerTests` (in `CircuitFromVideoTests.swift`): what step 2 changes and says, and step 3; that a video that follows
  has the line and one that does not keeps its settings; a circuit that cannot be written, which changes nothing; a definition that cannot be read, which is not written over; the Undo of step 4 given to a window that opens later; what
  a file comes to for the circuit in step 5, and that one with no edges leaves the driver's; the question of step 6 and what it changes, as the card and the video share it.

Held by no test, all but the last in the video's window:

- that the app asks again who may write once a panel or a question has been up, and that the controls which set the line, the
  circuit and the configuration refuse a file that began to follow (step 7: the rule is held, the asking is not);
- in step 5 **For This Video Only**, the video's own step of Undo, and what the video takes and says of a file for a place the
  app does not know, or of one with nothing new for the circuit;
- the button of step 6 in the inspector, its question there, and that Return cancels **Remove**;
- the words in the status line while sessions are read (step 4), and those for a definition that cannot be read;
- that VoiceOver reads the Logbook's line when it appears.
