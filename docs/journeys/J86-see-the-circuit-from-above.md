# J86 See the circuit from above
*Source: #918 — Replay drew the road over a plain green ground, so nothing round the track said where on
the circuit the cars were, although a public photo of nearly every circuit in the United States exists.*

1. Add a session driven at a circuit in the United States to the Logbook.
2. Choose the circuit in the sidebar. Its card says *Aerial photo: USGS NAIP* and the year it was taken.
3. Select the session and choose **Replay…**. The road lies on the photo, over the road's own hills, and
   under the map a line says whose photo it is.
4. Click **Aerial Photo** in the toolbar: the plain ground is back and the line is gone. Click it again
   for the photo. The window remembers which.
5. For a circuit from before there were photos, or with the setting off, press **Get Aerial Photo** on
   its card. Where there is no photo the card says so.
6. **Settings ▸ Logbook ▸ Get aerial photos of circuits** turns the fetching off, and says what is
   sent: a box around the circuit, to the US Geological Survey.

Tests: `AerialPhotoUITests.testANewCircuitsPhotoIsFetchedAndIsReplaysGround`,
`AerialPhotoUITests.testAPhotoIsFetchedByHandWithTheSettingOff`. Model: `AerialPhotoLookupTests`,
`AerialPhotoStoreTests`, `AerialPhotoPlanTests`, `TerrainMeshTests`.
