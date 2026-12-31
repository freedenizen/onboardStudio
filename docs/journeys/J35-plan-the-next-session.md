# J35 Plan the next session
*Source: #330 — instructors end a debrief with three goals for the next session, written down,
and open the next one by asking how they went. The app found the opportunities and forgot them
when the video closed.*

1. **Coach…** on a session in the Logbook, or **Session ▸ Coach…** from a video; **All Corners**, choose the lap to read and what it is compared with.
   (The walkthrough ends with the same plan made from the corners chosen on the way: J57.)
2. Under the opportunities, **Plan for Next Time ▸ Make a Plan** writes up to three experiments, one per
   corner that cost the most, in the window's own words ("Turn 4: brake where your session best did,
   12 m later, with the same pressure, and see whether the minimum speed comes up").
3. Edit any line to say it your way; Return or leaving the field keeps it. **Add to Plan**
   adds a blank line for the lap as a whole; the minus removes one; **Start Over** puts a plan from
   the current opportunities in its place.
4. The plan is kept for the circuit, not with the video (#937): the line under it says when it was made, from
   which lap, and for which circuit. **Undo Make Plan**, **Undo Edit Plan**, **Undo Remove from
   Plan** and **Undo Add to Plan** step back through it, in the Coaching window or in the Logbook.
5. Next time out at the same circuit, the Coaching window opens with that plan, whether the
   session has a video or not; the circuit's card in the Logbook has it too (J63).
6. With a circuit the app does not know there is no plan to make: the window says where to choose it.
7. A video that an earlier version saved can have a plan that its circuit has not, and asks about it once (J108).

Tests: `CoachingPlanUITests.testAPlanIsMadeEditedAndUndone`, `CoachingPlanUITests.testAPlanNeedsNoVideo`,
`CoachingFromLogbookUITests.testASessionIsCoachedWithNoProjectOpen` (no circuit). Model:
`NextSessionPlanTests`, `CoachingPlanTests`.
