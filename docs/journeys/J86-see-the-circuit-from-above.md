# J86 See the circuit from above
*Source: #918 — Replay drew the road over a plain green ground, so nothing round the track said where on
the circuit the cars were, although a public photo of nearly every circuit in the United States exists; and
#942 — so do open ones of the circuits of several other countries.*

1. Add a session driven at a circuit in the United States to the Logbook, or in another of the countries the
   user guide lists under *Where the photos come from*.
2. Choose the circuit in the sidebar. Its card says *Aerial photo: USGS NAIP* and the year it was taken, or
   the credit of the country's own agency. In a country with no open photos it says that instead, and in one
   that wants a key, [that](J90-get-photos-with-a-key.md). Where there are no open ones its edges can still be
   [measured on a satellite picture](J91-measure-edges-on-a-satellite-picture.md).
3. Select the session and choose **Replay…**. The road lies on the photo, over the road's own hills, and
   under the map a line says whose photo it is.
4. Click **Aerial Photo** in the toolbar: the plain ground is back and the line is gone. Click it again
   for the photo. The window remembers which.
5. For a circuit from before there were photos, or with the setting off, press **Get Aerial Photo** on
   its card. Where there is no photo the card says so, and so it does when no session there has a GPS position
   or none could be read (#965).
6. **Settings ▸ Logbook ▸ Get aerial photos of circuits** turns the fetching off, and says what is
   sent: a box around the circuit, to the mapping agency of its country. *Where the photos come from* lists them.

Tests: `AerialPhotoUITests.testANewCircuitsPhotoIsFetchedAndIsReplaysGround`,
`AerialPhotoUITests.testAPhotoIsFetchedByHandWithTheSettingOff`. Model: `AerialPhotoLookupTests`,
`AerialPhotoSourceTests`, `AerialPhotoTilesTests`, `AerialPhotoSourcesFetchTests`, `AerialPhotoTilesFetchTests`,
`AerialPhotoStoreTests`, `AerialPhotoPlanTests`, `AerialPhotoLapsTests`, `TerrainMeshTests`.
