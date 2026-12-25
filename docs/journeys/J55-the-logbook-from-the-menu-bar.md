# J55 The Logbook from the menu bar and the keyboard
*Source: #450 — the app opens on the Logbook, but the menu bar was the editor's: nothing in it acted
on a session, the Logbook's three views had no menu items or keys, Edit was dimmed throughout, and
the Video menu stood enabled with no video open, its items doing nothing.*

1. Open the Logbook (⌃⌘L) and select a session. The **Session** menu, between View and Video,
   holds what the buttons at the foot of its detail do: **New Video from Session** (⇧⌘N), **New
   Video from Session with Template**, **Add to Current Video**, **Coach…** (⌃⌘C), **Replay…**,
   **Map Attributes…** (⌥⌘A, #932), **Compare With**, **Export Coaching Debrief…**, **Show in Finder** (⇧⌘R) and **Remove from
   Logbook…** (⌘⌫). With no session on show they are dimmed.
2. **Session ▸ Coach…**, or ⌃⌘C, opens Coaching on that session. In a video ⌃⌘C is Video ▸
   Coaching…, as before: each window's item holds the key while it is in front.
3. ⌘2 shows Trends, ⌘3 the Season, ⌘4 Analysis, ⌘1 the sessions again — also under **View**, with a check by
   the one on show. **View ▸ Customize Toolbar…** can show the toolbar's names under its icons.
4. ⌘F puts the keyboard in the search field. While typing there, ⌘⌫ deletes to the start of the
   line, as in any text field; with the table of sessions in hand, ⌘⌫ asks to remove the selected
   session, and **Cancel** keeps it.
5. With no video in front, the Video, Arrange, Marker and Playback menus are dimmed, except
   **Map Attributes…**, which works without one. Its key goes to **Session ▸ Map Attributes…** while a
   session is chosen. Their keys are left
   alone, so Space, Delete and the letters do nothing in the Logbook.
6. **File ▸ Add Files to Logbook…** adds a day's files from any window: on the day chosen in the
   Logbook, else each on its own day. The Logbook's exports and **Import Logbook Export…** are in
   File while it is in front.
7. With a video in front of it, the Logbook is listed by name at the foot of the **Window** menu
   with the other open windows, and choosing it there brings it forward; so are Coaching, Replay,
   Analysis, Attributes, Templates and Keyboard Shortcuts while they are open (#758). It was only
   the command **Window ▸ Logbook** (⌃⌘L).

Tests: `LogbookMenuUITests.testTheSessionMenuActsOnTheSelectedSession`,
`LogbookMenuUITests.testTheKeysSwitchViewsFindAndRemove`,
`LogbookMenuUITests.testTheLogbookIsListedInTheWindowMenu`; File ▸ Add Files to Logbook… in
`TrackDayUITests.testAFolderOfSessionsIsEnteredAndReportedPerFile`.
