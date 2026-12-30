# J107 An old video asks whose line-up its second logger is to have

*Source: #936 — a second logger's file lined up in a video was lined up there alone: the Logbook knew nothing of it, or
had the two lined up another way, and nothing said so.*

1. Open a video that an earlier version saved, with a session's own file and its other logger's, which the video has 15 s
   into the first and the Logbook 17.5 s. It looks as it did. Above the preview a bar reads *“ecu” is not lined up as its
   session is in the Logbook*. Under that it says how the two are lined up there, that the file is *2.50 s later than
   here*, and what each answer does.
2. **Use the Logbook's**. The bar goes, the file moves, and **Line-Up** in its inspector reads *As in the Logbook*.
3. **Edit ▸ Undo Use the Logbook's Line-Up**: the file is where the video had it, and the bar does not come back.
4. In another such video, **Save to the Session**. Nothing moves in the video, which follows the session now. **Line Up in
   Logbook…** shows the session, whose other logger reads *Lined up by hand*. **Edit ▸ Undo Line Up ecu.csv** there gives
   the session its own back, also when the Logbook was not open as you saved, and the video follows.
5. In a third, the bar's **✕** (*Keep This Video's Own Line-Up*), or another **Start position** for the file in its
   inspector. The video keeps its own, and once it is saved it is not asked again when you open it.
6. A video whose session has the file and has not lined it up: the bar reads *“ecu” is lined up in this video and not in
   the Logbook*, and offers **Save to the Session** alone. The Logbook then reads the file with the session.
7. A file in the same place as in the Logbook asks nothing. Nor does one that is lined up nowhere, a second data file that
   is no session's other logger, or a video in which you chose **This Video's Own**. The two halves of a split file are one
   question. A video that also asks about its processing (J103) asks that first.

Tests: `LineUpQuestionUITests` for steps 1 to 5. What is asked, and of what, and steps 6 and 7: `LineUpQuestionTests` of the
model. What an answer does to the video and to the Logbook: `LineUpQuestionTests` of the app. That the video is as it was
saved: `Schema23ProjectTests`.
