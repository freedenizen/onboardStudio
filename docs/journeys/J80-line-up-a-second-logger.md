# J80 Line up a second logger by what both recorded
*Source: #562 — an ECU or CAN logger's CSV has RPM, throttle, pressures and temperatures but no
GPS, and its clock seldom agrees with the GPS logger's; clips line up by motion, but a second data
file only by its timestamps or by hand, so its channels drifted against the lap.*

1. Add the GPS logger's file to a video, then the second logger's. The video asks whose the
   second file is: answer **This Session**, and the logbook keeps it with the drive it shares
   (J84, #841). It lies as the Logbook has the two lined up ([J106](J106-a-video-has-its-sessions-second-logger.md)).
2. Select the second file and, to line it up for this video alone, choose **This Video's Own** under **Line-Up**. (A file
   that is a session of its own has no such menu, and this step is not needed.) Its **Synchronization** gains **Line Up with *first file***, a menu of the
   channels both files recorded that can place one against the other, RPM first, then speed,
   throttle and G, then any the logger named itself, named as the app names it everywhere
   (*front_brake (CAN bus)*). The same menu is on the file's right-click menu in the sidebar and in
   the **Session** menu for the selected data file, dimmed for the first file (#865). A channel that
   barely changes, only counts up (a fragment number, an elapsed time) or steps between a few states
   (a fix type, a satellite count) is not offered: it reads alike wherever the file is slid to.
   Neither is what the app works out itself (grip used, the lap delta) nor what describes the GPS
   receiver (its accuracy, its rate), as a class (#865).
3. Choose one. The second file slides along until that channel reads as it does in the first, and
   the status line says where it begins against the first and how well it matched (*Lined up by
   RPM: ecu begins 37.50 s after session (match 0.98)*). It is one step of **Edit ▸ Undo**.
4. When the match is not clear — revs that barely change, a channel that means something else in
   each file — nothing moves, and the status line says to try another channel or set the offset by
   hand.
5. When the two files share less than 20 s of the channel, no score can be trusted: nothing moves,
   and the status line says the files share too little data and how much a match needs (#842).

Tests: `DataAlignmentUITests.testASecondDataFileIsLinedUpByItsRPM`,
`DataAlignmentUITests.testLineUpWithIsInTheFilesMenuAndTheSessionMenu` (on the `.line-up` fixture
pair). Model: `DataAlignmentTests`, `DataAlignmentFixtureTests`, `DataAlignmentRolesTests`.
