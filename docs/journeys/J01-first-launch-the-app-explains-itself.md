# J1 First launch: the logbook explains itself
*Source: guide §1; #395 — the workflow begins with a track day, so the first thing on screen is the
logbook, with the start-a-project controls inside it. Before v0.34.0 a welcome window offered a
blank project, a template, Open Project…, recents and the sample.*

1. Launch. The **Logbook** window opens, alone: no project, no file panel and none of the other
   windows (Replay, Analysis, Attributes, …) appear until one is asked for (#863). With nothing in it yet, it says so and offers **New Track Day…**, **Add Files…** and **New
   Project**. The toolbar's **New Project** menu offers a **Blank Project**, every template (the
   built-in ones and yours), **Open Project…**, **Templates…** and **Open the Sample Project**.
2. **New Project ▸ Blank Project**: an **Untitled** project opens beside the logbook, which stays
   open — it is where the work comes from — with the welcome panel (Add Video…, Open the Sample
   Project, User Guide) and the Getting Started checklist in the inspector. **New Project ▸ Glass
   Cockpit** opens a project with that layout. Once the logbook holds sessions and one is
   selected, the same menu makes its projects from that session, under a heading that names it,
   and **New Project Without a Session** is the empty one (#449).
3. The first time, the three-step tour appears; **Next**, **Next**, **Done** dismiss it and it
   does not return on the next launch. **Skip** ends it on any card but the last, which has
   **Done** alone (#793). **Help ▸ Take the Tour** brings it back.
4. **Help ▸ Keyboard Shortcuts** opens the shortcuts window, grouped by what each key acts on; its
   lines wrap, and it can be made wider or taller (#866). **Settings ▸ Logbook** turns *Open the
   Logbook at launch* off to start on a blank project; **Window ▸ Logbook** (⌃⌘L) opens it any time.

Tests: `LogbookLaunchUITests` (the logbook at launch and alone, a blank project, a project from a template,
and New Project with a session selected),
`FirstLaunchUITests.testWelcomeAndGettingStarted`, `testTourStepsThroughAndCanBeRepeated`,
`testShortcutsWindowOpens`.
