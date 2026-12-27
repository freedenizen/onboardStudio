# J89 Draw the Track Map as a road at its real width
*Source: #918 — a Track Map drew the circuit as one line, however wide the track is. Where the circuit's edges
have been measured, the map can show the road the car is on.*

1. Measure the circuit's edges as in [J87](J87-check-a-circuits-edges.md), and make a video from a session
   driven there: **New Video** in the session's detail. The video takes a copy of the edges.
2. Add a **Track Map**, or select the one the template brought, and switch on **Road at its real width** in the
   **Road** section of its inspector. The map draws the tarmac between the two edges, with the dot on it.
   **Edit ▸ Undo Change Road** takes it off again.
3. Where only one edge is known, and in the pit lane, the map keeps its line, and the section says how much of
   the lap has both edges.
4. Put an edge right in **Track Edges…** in the Logbook. The video has its laps from there
   ([J98](J98-a-video-has-its-sessions-laps.md)), so it takes the edge too: the map draws it, and the status line says
   *This video followed the Logbook, where the track's edges changed.* Nothing is offered, and the video's Undo has no
   step of it; **Edit ▸ Undo** in the Logbook has the video follow back.
5. A video saved with an earlier version does not change. Its map's inspector, and the data file's **Track** section, say
   that the circuit's edges have changed and offer **Use the Circuit's Edges**. Click it, and the map draws them;
   **Edit ▸ Undo Use the Circuit's Edges** goes back to the video's own. After **Remove Edges** in the Logbook the offer
   is **Remove This Video's Edges**.
6. With a data file whose circuit has no edges, or that has no circuit, the switch is off and the line under it
   says why and where edges come from.

Tests: `TrackMapRoadUITests.testTheRoadIsSwitchedOnAndFollowsTheCircuitsEdges` (steps 1 to 4),
`TrackMapRoadUITests.testAnEarlierVideoIsOfferedTheCircuitsEdges` (step 5),
`TrackMapRoadUITests.testWithNoCircuitTheSwitchSaysWhyItIsOff`. Model: `TrackRoadTests`,
`TrackRoadModelTests`, `TrackMapRoadTests`, `TrackRoadProjectTests`.
