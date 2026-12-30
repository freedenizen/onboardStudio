# J106 A video has its session's second logger, lined up
*Source: #936 — a second logger's file was lined up once in the Logbook and again in each video, and a new video of the
session did not have it at all.*

1. In the Logbook choose a session with another logger that is lined up (J104, J105), and choose **New Video**. The video has
   both files, the second in its place beside the first. A file that is not lined up is not brought along.
2. Select the second file. Under **Synchronization**, **Line-Up** reads *As in the Logbook*, and the line below says how:
   *Lined up with “gps” by RPM (match 0.98) in the Logbook, and moves with it.*
3. **Line Up in Logbook…** shows the session. Line the file up by another channel there, or by hand. The video follows, and
   its status line says how far the file moved. **Edit ▸ Undo** in the Logbook moves it back in the video too. After
   **Clear Line-Up** the file stays where it was, and the line under the menu says that.
4. In the video choose **This Video's Own**. The file stays where it is, the fields that move it and **Line Up with** (J80)
   appear, and the Logbook moves it no more. **Edit ▸ Undo Use This Video's Own Line-Up**, or **As in the Logbook**, and it
   follows again.
5. A file added to a video and kept with **This Session** (J84) follows in the same way, once the Logbook has lined it up.
   Until then it can be placed in the video, which gives it the video's own line-up.
6. Open a video an earlier version saved. The second file reads *This Video's Own* and is where it was, and the video asks
   once whose line-up it is to have (J107).

Tests: `VideoLoggersUITests` (on the `.line-up` fixture pair). Model: `VideoLoggerFollowingTests`, `LoggerFollowingTests`
(a new video, live changes and Undo); a video saved before, `Schema23ProjectTests`.
