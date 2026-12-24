# J1 First launch: the logbook explains itself
*Source: guide §1; #395 — the workflow begins with a track day, so the first thing on screen is the
logbook, with the start-a-video controls inside it. Before v0.34.0 a welcome window offered a
blank video, a template, Open Video…, recents and the sample.*

1. Launch. The **Logbook** window opens, alone: no video, no file panel and none of the other
   windows (Replay, Analysis, Attributes, …) appear until one is asked for (#863). With nothing in it yet, it says so and offers **New Track Day…**, **Add Files…** and **New
   Video**. The toolbar's **New Video** menu offers a **Blank Video**, every template (the
   built-in ones and yours), **Open Video…**, **Templates…** and **Open the Sample Video**.
2. **New Video ▸ Blank Video**: an **Untitled** video opens beside the logbook, which stays
   open — it is where the work comes from — with the welcome panel (Add Clip…, Open the Sample
   Video, User Guide) and the Getting Started checklist in the inspector. **New Video ▸ Glass
   Cockpit** opens a video with that layout. Once the logbook holds sessions and one is
   selected, the same menu makes its videos from that session, under a heading that names it,
   and **New Video Without a Session** is the empty one (#449).
3. The first time, the three-step tour appears; **Next**, **Next**, **Done** dismiss it and it
   does not return on the next launch. **Skip** ends it on any card but the last, which has
   **Done** alone (#793). **Help ▸ Take the Tour** brings it back.
4. **Help ▸ Keyboard Shortcuts** opens the shortcuts window, grouped by what each key acts on; its
   lines wrap, and it can be made wider or taller (#866). **Settings ▸ Logbook** turns *Open the
   Logbook at launch* off to start on a blank video; **Window ▸ Logbook** (⌃⌘L) opens it any time.

Tests: `LogbookLaunchUITests` (the logbook at launch and alone, a blank video, a video from a template,
and New Video with a session selected),
`FirstLaunchUITests.testWelcomeAndGettingStarted`, `testTourStepsThroughAndCanBeRepeated`,
`testShortcutsWindowOpens`.
