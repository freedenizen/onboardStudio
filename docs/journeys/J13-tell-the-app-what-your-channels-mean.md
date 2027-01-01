# J13 Tell the app what your channels mean
*Source: #111, #89, #191, #192 — attributes are the app's words for what a value means, and every
logger names its channels differently.*

1. Add a data file, select it and choose **Video ▸ Map Attributes…** (⌥⌘A) or **Map
   Attributes…** in its inspector. The file is a session of the Logbook by then, so the window opens
   on its car, or on the session when it names none (#933), and lists one row per
   attribute, not per column, so nothing in it depends on which logger wrote the file.
2. The sidebar chooses the level: **This Session**, **This Car** or **All Sessions**
   ([J92](J92-map-a-cars-logger-once.md)). A video whose file does not follow the Logbook has **This
   Video** and the file under its name as well ([J93](J93-a-video-takes-its-sessions-mapping.md)).
3. A row nobody has touched still says which column feeds it — the placeholder reads
   `Automatic (speed)` — so it is clear what the importer matched.
4. Point **Brake pressure (front)** at the `brake_pressure_front` column by typing into *From*,
   set *Shows* to `bar`, and the row reports `kPa → bar`.
5. An attribute the file does not supply stays out of the way until *Show every attribute*.
6. A channel the file names itself — `canbus:analog_1` — is offered as a **source**, never as a
   row of its own.
7. **All of it from the keyboard** (#200): ⌘F, type `pressure (front)`, Return lands in that row's
   *From* field, type `brake_pressure_front` and Return. Tab walks the rows in reading order and
   Escape abandons a half-typed column.
8. **Channels with no names** (#657, #755, #921): a RaceChrono `.rcz` archive's usual channels are
   named as its CSV names them, and RPM, throttle, brake and gear fill by themselves; the ones the
   app does not know keep the logger's number. For those, an attribute that gauges on the video
   wait for is listed even with *Show every attribute* off, and says so; above the rows, the window
   says how many channels have only the logger's number, with a **?** to the guide; and each such
   channel in the *From* menu shows its range in the file (`canbus_29001 — 780 to 7,150 · 20 Hz`).
9. **The likeliest first, and a wrong pick said** (#789): for the RPM, throttle, brake and gear the
   *From* menu starts with the numbered channels that move with the car as that attribute does,
   under *Most Likely for RPM*, and the columns offered while typing in the field come in the same
   order, the first marked *most likely the RPM*; a name the file repeats (`distance`, `speed`) is
   listed once and says what the others are; the list opens with its first row clear of the header. Map the RPM to a
   channel that runs past the tachometer's top and the tachometer's inspector says so, naming the
   column, its range and the scale, with **Map Attributes…**; map it to a channel that sits at nought
   while the car moves and the inspector says that instead.
10. **The accelerometer's axes** (#817): the *From* menus of Lateral G and Longitudinal G start with
   the axes that follow the car on that axis by the GPS, each with its range and how closely it
   follows, gravity's axis left out; one that follows the car the other way round says *reversed*
   and is read reversed when chosen. With one axis mapped the G plot is not done: the other stays
   on the list, the accelerometer advice stays, and the next step says which axis is missing.

Tests: `AttributeMappingUITests` (mapping units, hiding unsupplied attributes, the scope sidebar,
`testAMappedAttributesRowInTheInspectorIsReadWithItsAnswer`,
the resolved source, `testTabWalksTheTableInReadingOrder`,
`testFilterAndReturnMapAnAttributeWithoutTheMouse`, `testEscapeAbandonsATypedColumn`,
`testTheShortcutOpensTheWindowOnTheSelectedFilesSession`,
`testTheNextStepLeadsToTheAttributesTheGaugesWaitFor`, `testTheListOpensWithItsFirstRowInView`),
`ImportReportUITests.testAPressureAttributeIsMappedToAColumnAndShownInBar`,
`testASourceChannelIsNotListedAsAnAttribute`. Model: `AttributeMappingTests`,
`AttributeVocabularyTests`, `DisplayUnitTests`, `AttributeFilterTests`, `AttributeMappingScopeTests`,
`LikelyChannelTests`, `RCZChannelNameTests`, `SourceColumnListTests`, `ScaleCheckTests`,
`LikelyAxesTests`, `RawAxesTests`, `ReversedAttributeTests`, `GPlotOneAxisTests`,
`ReversedMappingTests`, `AtLowestWhileMovingTests`.
