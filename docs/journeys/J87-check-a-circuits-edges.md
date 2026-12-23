# J87 Check a circuit's edges, and put one right
*Source: #918 — Replay guessed how wide the road was. A circuit's aerial photo shows where the tarmac ends,
and the app reads it off by itself, but a shadow, a tree or a paddock beside the track can mislead it.*

1. Add a session driven at a circuit in one of the
   [countries with open aerial photos](../user-guide.md#where-the-photos-come-from) to the Logbook, and choose the
   circuit in the sidebar. Once its aerial photo is there the card says *Track edges measured from the aerial photo; 3
   stretches to check.*
2. Click **Track Edges…** on the card, or choose **Session ▸ Track Edges…**. The photo is shown with your
   best lap there, the one the edges are measured along, and both edges. A session whose GPS is rated Poor does not
   count while there is another; if every one is, it is the best lap of them all. Edges that are sure are whole lines, stretches to check are dashed.
3. Press **Next**. The map goes to a stretch to check and selects the middle of it.
4. Put it right: drag the edge to where the tarmac ends, or press ↑ and ↓ to move it out and in, further with
   Shift. The edge either side follows, and there is one stretch less to check. If it was right as it was, press
   **Looks Right**. Where there is no edge at all the line is dotted and the sheet says that part of the edges
   is not measured, without counting it: drag along it to draw one, as far as you know it.
5. **Edit ▸ Undo** takes each change back while the sheet is open. Press **Done**: the card says the edges
   are adjusted by hand, Replay draws its road at them, and Coaching draws them behind the lines through a
   corner (not on a session whose GPS is rated Poor).
6. **Edit ▸ Undo Edit Track Edges** in the Logbook puts them back as they were.
7. **Remove Edges** takes them off the circuit, so Replay estimates the road again and Coaching draws none.
   They do not come back by themselves; **Measure Again** in the sheet reads them off the photo once more.

Tests: `TrackEdgesUITests.testAStretchIsPutRightFromTheKeyboardUntilUndone`,
`TrackEdgesUITests.testEdgesRemovedStayAwayUntilUndone`,
`TrackEdgesUITests.testCoachingDrawsACornerOnTheRoadUntilTheEdgesAreRemoved`. Model: `EdgeMeasurementTests`,
`EdgesInsideLapsTests`, `EdgeLapsTests`, `EdgeSessionsTests`, `AwkwardCircuitTests`, `FixtureCircuitEdgesTests`, `EdgeMeasurementPlanTests`, `EdgeOffsetsTests`,
`TrackEdgeEditorTests`, `TrackEdgeEditorSafetyTests`, `CircuitEdgesLineTests`, `TrackDefinitionEdgesTests`,
`TrackLibraryOverlayTests`.
