# J108 An old video offers its plan to the circuit

*Source: #937 — the plan for next time was kept in the video as well as with the circuit. Now it is the circuit's alone, and
a plan that never reached the circuit would be out of sight in the old video.*

1. Open a video that an earlier version saved, with a plan in it, at a circuit that has none. Above the preview a bar reads
   *This video has a plan for next time at Thunderhill Raceway Park*. Under that it says when the plan was made and from
   which lap, that the circuit has none, and each thing to try.
2. **Save to the Circuit**. The bar goes, the status line says where the plan is, and Coaching and the circuit's card in the
   Logbook show it.
3. **Edit ▸ Undo Save Plan to the Circuit**, in the video or in the Logbook: the circuit has none again, and the bar does not
   come back.
4. In another such video, the bar's **✕** (*Leave the Plan in This Video*). The circuit stays as it is, and once the video is
   saved it is not asked again when you open it. Coaching's plan section says that the open video has a plan of its own, and
   **Save to the Circuit** there still puts it with the circuit. It says so after step 3 too.
5. Where the circuit has an older plan the bar says when that was made, and saving puts this one in its place. Undo brings the
   older one back.
6. Where the circuit's plan is as new or newer nothing is asked, nor while the app does not know the circuit. A video that also
   asks about its data's processing (J103) or line-up (J107) asks that first.

Tests: `PlanQuestionUITests` for steps 1 to 5, but for the Logbook's window in 2 and 3 (`CoachingPlanTests`). What is asked, and step
6: `PlanQuestionTests` of the model, and `CoachingPlanTests`.
