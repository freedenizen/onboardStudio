# J32 Try an edit and walk away from it
*Source: #300 — every edit used to be written into the project file a few seconds after it was
made, so an experiment could not be abandoned: closing never asked, and the file already held it.*

1. Open a saved project and change something. The window's title shows *Edited*; the project file
   on disk is still the one last saved, however long the change sits there.
2. Close the window (⌘W). The app asks whether to save: **Save** writes the changes, **Don't Save**
   leaves the file exactly as it was.
3. If the app quits unexpectedly first, the changes were kept aside: on the next launch the project
   reopens with them, in one window, still marked *Edited* and still unsaved. Opening it again —
   from the Logbook or the Finder — brings that window forward (#825: a second window of the file
   as last saved used to open beside it).
4. Moving the playhead is not a change: a project with only its playhead moved closes without
   asking, and reopens — closed and opened again, or with the app — with the playhead where it was
   left (#820).

Tests: `SavingUITests` (an edit left for longer than the autosave interval is not in the file
after Don't Save; after the app is killed, the project reopens once, with the unsaved edit and
marked edited, on a blank project or on the Logbook, and opening it again keeps the one window —
`testUnsavedEditsSurviveACrash`, `testUnsavedEditsSurviveACrashIntoTheLogbook`,
`testOpeningAProjectBackFromACrashKeepsOneWindow`; the playhead comes back where it was left,
after a close and after a quit, and never asks to save).
