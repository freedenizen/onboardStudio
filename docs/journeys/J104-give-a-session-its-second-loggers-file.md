# J104 Give a session its second logger's file
*Source: #936 — a car's ECU or CAN logger has the oil pressure, the boost and the throttle, and the GPS logger the
laps. The Logbook kept the second file with the session and read nothing from it: its channels were there only in a
video, lined up again in each.*

1. In the Logbook choose the session, then **Add Logger File…**: under **More** at the foot of its detail, on its
   right-click menu, or in the **Session** menu. Choose the ECU's file.
2. The session lists it under **Other Loggers**, and the file is lined up by itself when the two leave no doubt. Its row
   says by what: *Lined up by RPM (match 0.98). The channels only it has are read with this session.* The file and its
   line-up are one step of the Logbook's **Edit ▸ Undo** (*Add ecu.csv to Session*).
3. Open **Coach…**, **Analyse Laps…**, **Replay…** or **Export Telemetry…**: the ECU's oil pressure is there with the
   GPS logger's laps. The laps, the best, the grip and every count are still the first file's.
4. Where there is a doubt — the files share too little, or their revs agree no better than two sessions at one circuit
   do — the file is kept and nothing is read from it: *Not lined up, so nothing is read from it.*, and why. Choose a
   channel from **Line Up with…** on its row, or **Line Up ecu.csv with…** in the **Session** menu. A match that is not
   clear changes nothing, and the row says so; **Line Up by Hand…** is for that (J105). **Clear Line-Up** in the same menu has the file read no more. Each is a
   step of Undo (*Line Up ecu.csv*, *Clear Line-Up*).
5. A file kept with the session from a video's question (J84) is lined up in the same way as it is added. One that was
   with a session before this is not, until it is asked: its row says it is not lined up.
6. A file that is the session's own, that the Logbook has as another session or with another one, or that is no data
   file, is not added, and an alert says why.

Tests: `SessionLoggersUITests` (on the `.line-up` fixture pair). Model: `LoggerMatchingTests`,
`UnaskedAlignmentTests`, `LoggerLineUpTests`, `LoggerReadingFilesTests`.
