# J38 See every track day
*Source: #347 — once sessions are kept they need a window: every track day in one list, narrowed by
circuit, car or year, with the numbers a driver asks about, and a way from any row into the work.*

1. **Window ▸ Logbook** (⌃⌘L): three columns, as in Mail. The sidebar lists **All Sessions**,
   then the circuits, cars and years the logbook knows, each with how many sessions; the table
   shows the personal-best star first, then date and time, the session's number on its day
   (1 for the first driven, #773), circuit, car, laps, best, optimal and fastest rolling lap,
   sortable by any column; sorted by **Session**, each day's sessions stay together, in order.
2. Type in the search field to narrow by circuit, car, driver, notes, tags or file name; pick a
   circuit, car or year in the sidebar to narrow to it.
3. Select a session: the third column shows its numbers, every lap with the best marked, the
   notes, the projects made from it and where the file is. Drag its edge to widen it: the toolbar
   follows, the list's buttons over the list and **New Project** and the search over the session
   (#503). It stays beside **Trends** and the **Season**, and says **No Session Selected** when
   there is none.
4. **Open as Project** starts a new project with the session's data file, called after the
   session and the time it began — *Sonoma Raceway, Sep 22, 2026, 3.15 PM*, so two sessions of a
   day are told apart (#759) — until it is saved (#481); **Add to Current
   Project** adds it to the project in front. **Show in Finder** and **Remove from Logbook…**
   (the file is not touched).
5. **Add Track Day…** in the toolbar, or files and folders dropped on the window, enter more.

Tests: `LogbookUITests.testTheLogbookListsSessionsAndAddsOneToTheProject`,
`LogbookColumnsUITests.testTheToolbarFollowsTheColumnsAndTheStarLeads`,
`SessionProjectNameUITests.testASessionsProjectIsCalledAfterItUntilItIsSaved`,
`LogbookClipsUITests.testAClipIsAssignedAndANewProjectHasVideoAndData` (the Session column). Model:
`LogbookFilterTests`, `LogbookTests`, `ProjectNamingTests`, `SessionNumberTests`.
