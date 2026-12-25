# J92 Map a car's logger once, from the Logbook
*Source: #932 — what a logger's channels mean belongs to the car it is wired into, and could be said only from an open
video, or in Settings for everything at once.*

1. Choose a session in the Logbook and choose **Session ▸ Map Attributes…** (⌥⌘A), or **Map Attributes…** under
   **More**, on its right-click menu, beside its file in the report of the import, or on the car's card. No video need
   be open.
2. The **Attributes** window opens on **This Car**, named in the sidebar and under the window's title; on **This
   Session** when the session names no car, and **This Car** is dimmed and says so. The columns offered are the
   session's file's.
3. Point **Throttle** at a column. The row says which column feeds it. Choose another session in the same car, and
   **Session ▸ Map Attributes…**, **This Session**: its Throttle is read from that column too, *from this car*.
4. A mapping made for one session that turns out to be how the car is wired: open the row's **…** menu, or right-click
   it, and choose **Move to This Car**. The session's own is cleared, it reads as it did, and every session in the car
   follows. **Move to All Sessions** goes one further, and is dimmed where the car maps the attribute differently.
5. **Edit ▸ Undo Change Attribute Mapping**, in this window, takes it back, both halves at once.
6. The sessions reached are read again in the background; a line at the foot of the window and of the Logbook's list
   says how far that is, and how many could not be read.
7. A session whose file has gone says so above the rows, and a column's name can still be typed; ⌘2, the import report,
   says it too.
8. Rename the car in the Logbook with the window open: it stays on the car, under its new name. Take the session
   out, or give it another car, while its mapping is on show: the window says so and shows no rows until a level is
   chosen.
9. What is set for a car or a session reaches the videos made from its sessions as well:
   [J93](J93-a-video-takes-its-sessions-mapping.md).

Tests: `LogbookAttributesUITests`, `LogbookMenuUITests.testMapAttributesBelongsToTheSessionInTheLogbook`. Moving to all
sessions writes Settings, so it is not driven on screen: `AttributeMappingChainTests`. Model: `AttributeWindowPlaceTests`,
`AttributeMappingChainTests`, `AttributeColumnsTests`, `LogbookMappingsTests`, `LogbookMappingUndoTests`,
`ReadOnceTests`.
