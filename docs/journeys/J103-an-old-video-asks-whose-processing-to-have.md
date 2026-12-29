# J103 An old video asks whose processing its data is to have

*Source: #935 — a video saved before its data could follow its session keeps the smoothing it had, and nothing said that
the Logbook read the same session another way.*

1. Open a video that an earlier version saved, with a data file that is a session of the Logbook, resampled to *10 Hz* in
   the video and not in the Logbook. It looks as it did. Above the preview a bar reads *“…” is not worked on as its
   session is in the Logbook*. Under that it names **Resampling**, says what an answer does, and that the map's line and
   the lap times can change with it.
2. **Use the Logbook's**. The bar goes. The file's inspector reads *As in the Logbook* and *Resampling: As recorded*,
   and the status line says that the positions are as recorded again.
3. **Edit ▸ Undo Use the Logbook's Processing**: the video has its 10 Hz back, and the bar does not come back.
4. In another such video, **Save to the Session**. The file follows, at *10 Hz*. **Edit in the Logbook…** opens the
   **Attributes** window, where the session says *10 Hz · set here* and *Off · set here* for the smoothing. **Edit ▸ Undo
   Change Processing** in that window takes it back from the session; the video's Undo leaves it there.
5. In a third, the bar's **✕** (*Keep This Video's Own Processing*). Nothing changes, and once the video is saved it is
   not asked again when you open it.
6. In another, change **Resample** in the file's inspector, or choose **As in the Logbook** there: that is the answer, and
   the bar goes.
7. Split the file at the playhead with the bar up: it says *(in 2 parts)*, and one answer is for both.
8. A video with several such files asks about one after the other. A file whose settings are its session's asks nothing,
   nor does one that is another file by now, or whose session is not in this Logbook. Nor does a video in which you
   chose **This Video's Own**.

Tests: `ProcessingQuestionUITests` for steps 1 to 7; that the answer is still there when the video is opened again, and
step 8, `ProcessingQuestionTests`. What is read before and after an answer: `ProcessingQuestionReadingTests`,
`Schema22ProjectTests`.
