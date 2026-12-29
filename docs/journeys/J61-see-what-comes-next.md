# J61 See what comes next in a new video
*Source: #451 — a new video with a clip and a data file in it showed the picture with nothing
drawn on it, and nothing on screen said gauges came next. The checklist that did was the last
section of the video's inspector, below the fold, and gave way to the new file's inspector as
soon as the file was added.*

1. **File ▸ New**, and add a clip: a bar above the preview says *Next step: Add the data*, what
   that means, and **Add Data File…**.
2. Each step done moves it on — the data lined up with the clip, gauges (**Apply the Classic Dash
   Template**), then Export, ticked once the video has been exported. The video remembers the
   export, with no step in Undo: saved and opened again, it does not ask for the export (#793).
3. **Show All Steps** clears the selection and shows the whole **Getting Started** checklist, now
   first in the video's inspector.
4. The bar's ✕ hides it and the checklist; **Help ▸ Show Getting Started** brings them back.
5. **Gauges with nothing to draw** (#658, #755): a template's tachometer, gear and G plot on a data
   file that has no such channel make the next step *Give 3 gauges their data*. When the file has
   channels known only by the logger's numbers — a RaceChrono `.rcz` archive with channels the app
   does not know — the bar says that is why; where the window is too narrow for the words
   beside the buttons, the buttons go on a row beneath them, and the window keeps its size. In a low
   window the words are cut short, and the pointer resting on them shows them in full. **Map
   Attributes…** opens the attribute window, on the session's car or the session (#933), with the attributes those gauges wait for listed and
   marked (*RPM on the video has no data*), the keyboard in the first one's *From*, the window's
   notice about the numbered channels with a **?** to the guide, and each numbered channel's range
   in the *From* menu. Mapping one makes its row ordinary and the bar's count drop; **Remove Them**
   takes the gauges out instead.
6. **A gauge that reads past its scale** (#789): before the export, a dial or bar whose value is
   past the top or the bottom of its scale for much of the session makes the next step *Check what
   1 gauge reads*, with **Map Attributes…** and **Select Gauge**, whose inspector says what it reads.

Tests: `GettingStartedUITests.testANewProjectSaysWhatComesNext`,
`GettingStartedUITests.testAnExportedProjectStaysExported`, `FirstLaunchUITests`,
`AttributeMappingUITests.testTheNextStepLeadsToTheAttributesTheGaugesWaitFor`. Model:
`ObjectsWithoutDataTests`, `UnnamedChannelsTests`, `ScaleCheckTests`, `OffScaleWordingTests`,
`ProjectExportRecordTests`.
