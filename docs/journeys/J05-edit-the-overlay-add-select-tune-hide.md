# J5 Edit the overlay: add, select, tune, hide, delete, undo
*Source: guide §5; RaceRender display objects and properties; Telemetry Overlay gauge editing.*

1. **Add Object ▸ Speedometer** adds a gauge bound to the data input; it is selected and its
   inspector shows the Gauge Designer with the channel picker.
2. Rename it in the inspector; the sidebar follows.
3. Change the channel; pick a different speed unit.
4. The eye toggles visibility; the sidebar label reflects it.
5. **Project ▸ Delete Selected Object** removes it; **⌘Z** brings it back; **⇧⌘Z** removes it
   again. **Edit ▸ Delete** removes a selected object too, where a Mac user looks first (#893);
   **Edit ▸ Cut**, **Copy**, **Paste** and **Duplicate** (⌘D) copy it, here or into another
   project (J85).
6. **Add Object ▸ Throttle Bar** and **▸ Brake Bar** add the two bars a driver looks for, each
   called by its name in the sidebar and in **Edit ▸ Undo**; the brake bar reads whichever brake
   channel the file has. Variants of one object share a line: **Delta Bar ▸ Time**, **Light ▸ ABS**.

Tests: `ObjectEditingUITests.testAddRenameRetuneHideDeleteUndo`,
`GroupLockUITests.testEditDeleteDeletesTheSelectedObject`,
`NamedBarsUITests.testThrottleAndBrakeBarsAreAddedByName`.
