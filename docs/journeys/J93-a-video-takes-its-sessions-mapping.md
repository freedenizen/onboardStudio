# J93 A video takes its session's attribute mapping
*Source: #933 — a column mapped for a car in the Logbook reached every session and none of the videos, so the same
logger was mapped again in each video.*

1. In the Logbook, choose a session and **New Video**. Its data is read as the Logbook has it: the data file's
   inspector says *Follows the Logbook's mapping* and which session.
2. **Video ▸ Map Attributes…** (⌥⌘A) opens the **Attributes** window on the session's car, or on the session when it
   names none. The attributes that the video's gauges wait for are marked there. There is no **This Video**.
3. Point **Throttle** at a column. The video's data is read again and its gauges draw it, and so do the car's other
   videos when they are next opened.
4. **Edit ▸ Undo Change Attribute Mapping**, in the Attributes window, takes it back, and the video follows. The
   video's own Undo is about the video.
5. Change the mapping with the video closed: as it opens, the status line names the attributes that changed, and the
   video is marked edited. With nothing changed it is not.
6. **A video from an earlier version** draws as it did, whatever its session and car are given. The window opens on its
   file, under the video's name. **Follow the Logbook's Mapping…**, in the file's inspector or above the rows, moves it
   over: at once when nothing would change, and else it asks. A personal best or a reference lap from another session
   that would be read another way is such a change, and the question names it. **Keep This Video's Mapping** gives it
   to the session, over what is set there, which is named; **Use the Logbook's** takes the car's; **Cancel**, or
   Escape, changes nothing, and Return chooses none of them.
7. **Edit ▸ Undo Follow the Logbook's Mapping**, in the video, brings its own mapping back. What the session was given
   stays there until **Undo** in the Attributes window; the status line says so.
8. Add a second data file to such a video: it follows its session, unless something is set for **This Video**, which it
   then reads. The status line says so, and following is offered.
9. On a Mac without the session, the video draws from the copy it keeps, and the file's level in the window changes
   that copy.
10. **Relink…** a missing data file to another drive, or to a file that nothing shows to be the same one (#993): the
    inspector says under the file that it goes with no session in the Logbook, or the status line names the session it
    goes with now. To another export of the same drive it stays with its session. Once the video is saved and closed, the
    session it left lists it no more under **Videos** (#1096).

Tests: `VideoMappingUITests`, `SavingUITests.testAVideoRelinkedToAnotherDriveLeavesItsSessionsListOnceSaved`. Model: `VideoFollowsMappingTests`, `VideoMappingTests`, `VideoMappingReadingTests`,
`MappingQuestionTests`, `RelinkedMappingTests`, `RelinkedSessionTests`, `RelinkedSessionModelTests`, `Schema19ProjectTests`, `AttributeWindowPlaceTests`, `FollowingRecordsTests`.
