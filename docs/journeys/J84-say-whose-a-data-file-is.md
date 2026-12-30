# J84 Say whose a data file is
*Source: #841 — every data file added to a video went into the Logbook as a session of its own.
An ECU's or CAN logger's file added beside the GPS logger's was the same drive counted twice: in
the car's totals, its laps and its grip range, and as a new session filed under the car of an
earlier day that nobody had chosen.*

1. Add the GPS logger's file to a video. It goes into the Logbook as it always has, with no
   question.
2. Add a second data file — drop it on the window, or **Add Data File…**. When the Logbook does not
   know it, a sheet asks whose it is: one row a file when several are added at once, each with what
   it **Belongs to**:
   - **This Session** — another logger of the drive already in the video;
   - **New Session** — a session of its own (another car, another circuit, another run), with the
     **Car** it will be filed under shown and changeable;
   - **Another Session in the Logbook** — a second pop-up lists the Logbook's sessions, that day's
     first;
   - **Don’t Add** — that file stays out of the video.
   The sheet proposes *This Session* when the file's clock ran while the video's first file was
   recording, *New Session* when it did not, and says which under the file's name. A second
   logger's clock is often wrong, so the answer is the user's. **Cancel** adds none of the files.
3. Answer **This Session** and **Add**. The file joins the video (one step of **Edit ▸ Undo**,
   *Add Data*) and the status line says it was kept with the session as another logger. It takes
   its place beside the first when the Logbook has lined the two up (J106); **Line Up with *first file*** is for a video
   that is to have its own way (J80).
4. In the Logbook the drive is still one session: its counts, laps, best and grip are the first
   file's. Its detail lists the file under **Other Loggers**, with **Show in Finder** and **Remove
   from Session**, a step of the Logbook's Undo (*Remove ecu.csv from Session*). When the two match without a doubt it
   is lined up with the session there too, and the Logbook reads the channels only it has (J104, #936).
5. The same file added to a video again, or to the Logbook with **Add Files to Logbook…**, is
   found as that session and not asked about.

Tests: `WhoseFileUITests.testASecondLoggersFileIsKeptWithTheSession`. Model: `WhoseFileTests`,
`LogbookFurtherFilesTests`.
