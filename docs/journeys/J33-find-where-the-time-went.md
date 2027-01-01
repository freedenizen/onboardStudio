# J33 Find where the time went
*Source: #321, #322 — every coaching product surveyed ranks the corners by time lost and says what to
change; the app showed sector deltas and left the rest to the driver.*

1. **Session ▸ Coach…** (⌃⌘C), then **All Corners** in the toolbar (the window opens on the
   walkthrough, J57, until All Corners was used last). It reads the lap at the playhead against
   the session's best lap. The headline says how far behind it finished and how the two were
   lined up.
2. Choose the **Lap** to read and what it is **Compared with**: the best lap, the fastest rolling
   lap, the optimal lap spliced from the best sectors, another lap, or another session's in the Logbook.
   **Line up by position** matches two laps of one session by where the car was instead of metre
   for metre, for a corner driven two different ways on purpose (#333).
3. Read the **Opportunities**: the three corners that cost the most, each with the phase, what
   happened and what to try. **Show Me** moves the playhead to where braking began for that corner
   on the lap being read, and the preview shows it. With no clip in the video yet, the corner's detail says so and has
   **Add Clip…** (#1080).
4. Sort the **corner table** by any column — time lost, brake point, minimum speed, exit speed,
   throttle, consistency — and select a row to go to that corner's turn-in. The corner's detail
   opens beside the table: the time lost per phase, both laps' readings with their sources, and
   the two lines through the corner with brake points and slowest points marked. At a circuit whose
   edges are known the lines lie on the road between them, dashed where an edge is still to be checked,
   and the line below says how far they can be trusted (#918). The table keeps its next corners in reach beside the
   detail, whatever the window's size: the opportunities above it scroll (#1077).
5. **Compare in Video** lays the video out with both laps' pictures over that corner, the
   export range set to it, and the video comes forward; its **Undo Compare Laps** puts the layout back.
6. **Undo**, with the Coaching window in front, steps back through the lap and reference choices. Both are kept with the
   session in the Logbook, and the video is not changed by them (#937).

Tests: `CoachingUITests.testTheCoachingWindowRanksCornersAndShowsThem`, `CoachingTableUITests`,
`TrackEdgesUITests.testCoachingDrawsACornerOnTheRoadUntilTheEdgesAreRemoved`. Model: `CornerPictureTests`,
`CoachingAnalysisTests`, `CornerMetricsTests`, `CoachingReferenceTests`, `LapAlignmentTests`,
`CoachingSettingsTests`. Layout: `AdviceAboveTableTests`.
