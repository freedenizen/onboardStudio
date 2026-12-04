# J82 Keep a lost GPS fix out of the video
*Source: #780 — a project made from a camera's recording drew the speeds the camera reported
while it had no proper fix, often twice the car's: a speedometer leapt, a graph spiked, and the
Stat Card's top speed was a number the car never did, beside a Logbook that already left it out.*

1. Make a project from a session whose GPS lost its fix for a while, or add its file to one.
2. Choose the data input. Its **Unsound GPS** section says how many stretches the file has where
   the GPS had no proper fix or a position jumped, and **Leave out speed where the GPS was
   unsound** is on.
3. Play through a short stretch: a dial's needle, a bar and a graph run straight from the speed
   before it to the speed after. Through a longer one a dial has no needle, values read `--` and
   a graph's line breaks.
4. Set **Bridge up to** to bridge longer or shorter stretches (3 s at first); ⌘Z puts it back
   (*Undo Change Speed Bridge*).
5. A Stat Card's top speed is the highest sound reading, as in the Logbook.
6. A project saved by an earlier version shows every reading, as it did, with the switch off;
   turning it on leaves them out (*Undo Leave Out Unsound Speed*).

Tests: `UnsoundSpeedUITests.testTheInspectorSetsTheBridgeAndUndoesIt`. Model: `ShownReadingTests`,
`UnsoundSpeedImportTests`, `UnsoundSpeedMigrationTests`, `UnsoundSpeedRenderTests` (goldens
`speedometer-unsound-long-7s`, `speedometer-unsound-short-2.5s`, `graph-unsound-10s`).
