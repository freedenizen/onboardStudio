# J101 Set how a car's data is worked on, from the Logbook
*Source: #935 — smoothing, resampling and calculated fields change what a session is, for Coaching as much as for a
gauge, and could be set only in a video.*

1. Choose a session in the Logbook, **Session ▸ Map Attributes…** (⌥⌘A), then **Processing** at the top of the
   **Attributes** window (⌘3). It is on **This Car**.
2. Set **Smoothing** to *1 s*. The row says *1 s · set here*. Under the settings the window says that lap, sector and run
   times never move with them. The sessions of the car are read again in the background; the line at the foot says how
   far that is.
3. Choose **This Session** in the sidebar: *1 s · from this car*, and the menu reads *Automatic (1 s)*. Choose **Off**:
   *Off · set here, over 1 s from this car*. Choose **Automatic** and it follows the car again.
4. **Edit ▸ Undo Change Smoothing**, in this window, takes each step back.
5. On **This Car**, **Add Calculated Field…**. Type a name and the start of an expression: the sheet says what is wrong
   with it, and **Add** is dimmed until it is right. **Insert Channel** writes a channel of the file for you. The sheet
   stays with what you typed when you go to the Logbook and choose **Map Attributes…** for the same session again.
6. On **This Session** the car's field is listed, *from this car*, with nothing to change it by. Add one with the same
   name: the sheet says which it replaces, and so does its row once it is added. Remove it, or undo, and the car's is in
   force again.
7. **Edit…** on a field's row changes it and the button beside it removes it, each a step of Undo; a sheet you
   **Cancel** is none. Remove a field that another one reads, and that one's row says what it no longer finds.
8. On **All Sessions** there are the calculated fields alone, and the view says where the rest is set.
9. Coaching, Analysis or Replay open on the session reads it again. So does a video whose data file says *As in the
   Logbook*; one that says *This Video's Own* stays as it was
   ([J102](J102-a-videos-data-is-worked-on-as-its-session-is.md)).

Tests: `ProcessingUITests`. All sessions' fields are this Mac's Settings, so none is added on screen:
`DataProcessingUndoTests`. Model: `ProcessingChainTests`, `CalculatedFieldCheckTests`,
`CalculatedFieldReadingTests`, `ExpressionFaultTests`,
`DataProcessingTests`, `CalculatedFieldLevelsTests`; that times stay as recorded, `RecordedTimingTests`,
`LogbookProcessingReadingTests`.

<!-- Picture wanted for the user guide, under "Smoothing, resampling and calculated fields": the Processing view on This
     Session, with one setting from the car, one set here, and a calculated field that replaces the car's. It is not
     marked in the guide itself, whose help book would print the comment. -->
