# J109 Give a video its own lap to compare with

*Source: #937 — the lap a video compares with was chosen in the Coaching window, away from what draws it, and trying another
lap there changed a video that was finished.*

1. In the Logbook, **Coach…** on a session, and choose the lap and what it is compared with. **New Video** of the session begins
   with both.
2. In the video, select a Corner Callout. Under **Compared With** in the inspector, choose **Fastest rolling lap**. Every callout,
   map and ghost of the video is read against it, and so are the debrief and the corner clips.
3. Add a **Track Map**. It has no such section until one of its Coaching options is on; then it shows the same choice, as the
   video has one.
4. **Edit ▸ Undo Change Comparison** takes the choice back.
5. **Export** ▸ *Range* ▸ **Every corner, one file each**, or **Video ▸ Export Coaching Debrief…**: choose the **Lap** there as
   well. The sheet lists what it will write once it has read the lap, or says that the lap's corners are outside this video.
6. **Session ▸ Coach…** (⌃⌘C) from the video, or **Coach…** on the session in the Logbook, and choose another lap. The video draws
   what it did.
7. With a second data file in the video, an object on that one says whose laps are compared. **Compare This File's Laps** changes
   over, in one step of Undo.

A video saved by an earlier version keeps its own traffic marks until it is asked (J110).

Tests: `VideoComparisonUITests` for steps 2 to 5. Steps 1, 4, 6 and 7: `VideoComparisonTests`. What begins and what asks:
`CoachingSettingsTests`.
