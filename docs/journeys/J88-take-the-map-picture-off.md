# J88 Take the Apple Maps picture off a map
*Source: #919 — a Track Map could draw an Apple Maps picture behind the circuit, and so put it in every
frame of the exported video, which Apple's terms do not expressly allow for a published one.*

1. Open a project saved with a map picture. It plays and exports as it was saved.
2. Select its **Track Map**. **Map Background** in the inspector names the picture — *Apple Maps
   satellite picture* — and says where it comes from and why new maps offer none.
3. Press **Remove Background**. The circuit is drawn on its own, and the section is gone.
4. **Edit ▸ Undo Remove Map Background** brings the picture and the section back.
5. Add a new **Track Map**: it has no **Map Background** section.

Tests: `MapPictureUITests.testASavedPictureIsNamedRemovedAndBroughtBack`, on an invented picture. Model:
`MapPictureTests`, `MapSnapshotTests`.
