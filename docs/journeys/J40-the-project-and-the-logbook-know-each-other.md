# J40 The video and the logbook know each other
*Source: #349 — if the logbook only filled from its own Add Track Day…, the sessions people actually
work on would never reach it, and the video's details would be typed again though the logbook
already knew them.*

1. **Video ▸ Add Data File…** as always. Once the file has loaded, the status bar says
   *Entered Sonoma in the logbook*: the session is in **Window ▸ Logbook** too, and the input
   remembers which entry is its own. A file already in the logbook (the same bytes) is the same
   entry, not a second one, and so is another export of a session the logbook has (#465).
   Settings ▸ Logbook turns this off.
2. The video's blank **car** and **driver** details are filled from the entry, as the track and
   the day already are from the file.
3. Save the video and the entry's detail lists it under **Videos**, as a link that opens it;
   every video exported from the video is listed under **Exports**, as a link that shows it in
   the Finder.
4. Move the data file: a video whose path no longer finds it takes the place the logbook's
   bookmark still knows (*Found session_3.csv where the logbook last saw it*, undoable); a logbook
   entry whose path is stale learns the video's. Once, on opening.
5. A clip added beside the data is entered with the session too, and follows the Logbook's line-up, when
   the camera's own clock or a convincing match of its sound and movement puts it there (#930). Otherwise
   it stays with the video.
6. Opening a video saved by an earlier version changes nothing it renders: none of this touches a video
   the user did not just add a file to. A video that follows the Logbook takes a line-up corrected there
   when it opens, and says so (J4).

Tests: `LogbookLinkUITests.testADataFileAddedToAProjectIsEnteredInTheLogbook`. Model:
`LogbookLinkTests`, `ClipEnrolmentTests`.
