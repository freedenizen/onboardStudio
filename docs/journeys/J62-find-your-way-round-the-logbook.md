# J62 Find your way round the Logbook
*Source: #452 — the app opens on the Logbook, which explained what it stores and not what to do
with it. The tour covered the editor only, Help ▸ Take the Tour was dimmed in the Logbook, and Help
▸ Show Getting Started changed nothing that could be seen there.*

1. The first time the Logbook opens, a three-step tour shows its sidebar, its sessions and the
   chosen session's detail. Each card sits beside what it is about: the first just past the
   sidebar, at the top of the middle, off the Getting Started list and off the empty Logbook's
   **New Track Day…** (#761); the second at the foot of the sidebar, off the Getting Started list
   it used to hide three steps of (#793), except in an empty Logbook, where that foot reached
   into the middle and hid **New Track Day…** at the window's first size: there it takes the first
   card's place, above the empty Logbook's three buttons, where the list will be (#806). The last
   card has **Done** alone, where **Skip** would do the same. **Help ▸ Take the Tour** runs it again while the Logbook is in front.
2. With no session chosen, the detail column holds **Getting Started**: add a track day's files,
   say what was driven, line the clips up with the data (#929), make a video of a session, be coached through a lap, see how you are getting
   on. Each step is ticked from what the logbook holds (a car on every session, a place for every clip that goes with one, a video made from
   one) or once you have done it (Coach…, or Video ▸ Coaching… on a video with a data file,
   on a session with a complete lap — #891; Trends or Season).
3. Each step left has its button: **Add Files…**, **Show the Day** (the newest day with a session
   that has no car), **Line Up a Clip…** (the newest session's that nothing lines up), **Choose the Newest Session with Laps**, **Coach the Newest Session with
   Laps** (the newest session with a complete lap, not the camera's own recording — #891; of
   those, the newest whose GPS is not rated Poor by the thresholds in Settings, else the newest
   with a complete lap, as each button's help tag says — #908), **Show Trends**. Coaching opened
   on a session rated GPS Poor says so above the corners, in the Logbook's words (#908).
4. With every step done, a last line says so and the list stays until hidden (#891).
5. **Hide** puts it away, leaving *No Session Selected*; **Help ▸ Show Getting Started** brings it
   back, finished or not.

Tests: `GettingStartedUITests.testTheLogbookHasAChecklistAndATour`,
`GettingStartedUITests.testTheTourStartsBesideTheSidebar`.
