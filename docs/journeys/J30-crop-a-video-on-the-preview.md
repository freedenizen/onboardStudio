# J30 Crop a clip on the preview
*Source: #276 — a clip's crop was four sliders in the inspector, with no sight of what was being
cut; Final Cut Pro, DaVinci Resolve, iMovie and Photos all crop on the picture.*

1. Select the clip; **Crop on Preview** in its Crop section, **View ▸ Crop Picture** (⇧C), or
   the crop button at the left end of the transport. A bar opens above the preview; the preview
   shows the clip's whole picture, overlays put away, with the crop drawn over it and what it
   cuts dimmed.
2. Drag an edge or a corner in to cut the picture back, or drag inside to move the crop; the
   arrow keys move it. **Shape** holds it to Freeform, the picture's own shape, 16:9, 9:16, 4:3 or
   Square (a fixed shape is applied at once, as large as it fits). **Rotate Left** and **Rotate
   Right** turn the picture a quarter turn; the flip buttons mirror it.
3. **Done** (Return) keeps it, as one step that **Edit ▸ Undo Crop Clip** takes back; **Cancel**
   (Escape) puts it back as it was; **Reset Crop** shows the whole picture again, upright, and a
   session that ends on it is **Edit ▸ Undo Reset Crop**, as it is from the inspectors. **Crop |
   Frame** in the bar switches to framing every clip without leaving.
4. The **Camera** object's inspector has the same crop (#759): its **Crop** section says what the
   crop is now, and has **Crop on Preview**, **Reset Crop** and **Show Crop Settings**, which
   opens the clip's inspector at every edge, the rotation and the flips.

A clip whose shape is not the frame's arrives cropped already (#705): added to play across the
whole frame, a 4:3 recording in a 16:9 video loses an eighth top and bottom so that it fills it,
as the 16:9 **Shape** here would do, and the status line says so. **Edit ▸ Undo Fill the Frame**
puts the bars back; so does **Reset Crop** here, and dragging inside the crop chooses what is kept.

Tests: `CropAndFrameUITests.testACameraOfAnotherShapeFillsTheFrame` (a 4:3 clip comes in cut top
and bottom, and Undo shows it whole with the clip still there); model: `FrameFillingTests` (which
clips are filled and which are left: one of the frame's shape, one cropped already, one in part
of the frame, one that would lose most of itself, one added to a video with bars).
`CroppingUITests` (an edge dragged in and a quarter turn are one undo step; a square is
fitted and Cancel puts it back; the bar's Reset Crop is the step Undo Reset Crop; the Camera
object's inspector says the crop, resets it and leads to the clip's). Model: `PictureSummaryTests`. Model: `CropEditingTests` (the crop carried through flips and
turns and back, edges found along their length, limits, a window moved whole, a shape held).
