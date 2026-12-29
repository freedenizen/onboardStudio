# J105 Line a second logger's file up by hand
*Source: #936 — the match by a channel both loggers recorded is not always clear, and two loggers may have no such
channel at all; then the file could not be lined up with its session, and nothing was read from it.*

1. In the Logbook choose a session with another logger (J104). On the file's row under **Other Loggers** choose **Line Up
   with… ▸ Line Up by Hand…**; **Line Up ecu.csv with…** in the **Session** menu has it too.
2. A sheet draws a channel from each file, the one over the other, along the session's time. It opens on the line-up
   there is, else with the two beginning together. **Channel** chooses another that both recorded.
3. Type the **Offset** in seconds, press ↑ or ↓ in the field for a hundredth, or nudge the file with the buttons beside
   it: a second or a tenth, earlier or later. The file's line slides along the session's as the offset changes, with every digit typed. Below,
   the sheet says where the file begins and ends against the session, and how well the channel matches there.
4. To place it closely, choose **1 Minute** or **10 Seconds** from **Show**, and slide to a place with something to see.
5. **Line Up** keeps it: the row says *Lined up by hand. The channels only it has are read with this session.* It is one
   step of **Edit ▸ Undo**, *Line Up ecu.csv*. **Cancel** changes nothing, and so does **Line Up** with the offset as it
   was: a file lined up by RPM still is.
6. Where the two have no channel in common the sheet says so in place of the lines, and the offset can still be set.
   Where none of the file would fall within the session, it says that, and **Line Up** is dimmed.

Tests: `LoggerByHandUITests` (on the `.line-up` fixture pair). Model: `LoggerByHandTests`, `ChannelTraceTests`,
`LoggerByHandSheetTests` (its size).
