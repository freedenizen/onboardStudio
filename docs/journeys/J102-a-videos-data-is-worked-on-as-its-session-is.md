# J102 A video's data is worked on as its session is

*Source: #935 — smoothing set for a car in the Logbook did not reach the videos of its sessions, so a gauge and
Coaching showed two speeds for one corner.*

1. Make a video of a session, or add a data file that is one. Select the file in the sidebar. Under **Processing** in
   the inspector, **Settings** reads *As in the Logbook*, and the four settings are listed with what is in force. The
   session's calculated fields are listed further down.
2. Choose **Edit in the Logbook…**. The **Attributes** window opens on the session's **Processing** view. Set
   **Smoothing** to *1 s*; the foot of the window says which videos follow.
3. Back in the video the row reads *Smoothing: 1 s*, and the status line says that the video followed. The map's line
   and the lap times are where they were.
4. Choose **This Video's Own** under **Settings**. The controls are there, set to what was in force. The line under the
   menu says that smoothing and resampling now reach the positions too, so the map's line and the lap times can differ.
5. **Edit ▸ Undo Use This Video's Own Processing**: it follows again.
6. Open a video an earlier version saved. It reads *This Video's Own*, and looks as it did, whatever its session has.
   Choose **As in the Logbook** and it follows; **Edit ▸ Undo Use the Logbook's Processing** gives it its own back. Where
   its settings are not its session's, it asks ([J103](J103-an-old-video-asks-whose-processing-to-have.md)).

Tests: `VideoProcessingUITests`. Model: `VideoProcessingFollowingTests`; that it is read as the Logbook reads the
session, `VideoProcessingReadingTests`; a video saved before, `Schema22ProjectTests`.
