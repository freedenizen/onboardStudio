# J91 Measure a circuit's edges where nobody has an open photo
*Source: #942 — most circuits, every British one among them, are in no country's open photos, so their edges could
not be measured, though Mapbox and MapTiler let a driver measure on their satellite pictures for non-commercial use.*

1. Add a session driven at a circuit in the United Kingdom to the Logbook, and choose the circuit in the sidebar. Its
   card says *No open aerial photos for this country (United Kingdom)*, and that **Track Edges…** can measure on a
   satellite picture instead, with a key of your own.
2. Press **Enter Key…**. Settings opens at **Keys for Satellite Pictures**, which says whose use this is for, that the
   requests count against your account and how many there are at most, and that Mapbox is asked first with both keys
   entered. Paste a key and press **Check Key**.
3. Click **Track Edges…** on the card. It says who will be asked, and that the picture is not kept. Press **Get
   Satellite Picture**.
4. The edges are measured and shown on the picture, with the company's logo on it and its credits beside it, as links. Put them right as on
   any photo, and press **Done**.
5. The card says *Track edges measured from the aerial photo* and how many stretches there are to check. Replay draws
   its road at them, over the plain ground: the toolbar's **Aerial Photo** is dimmed, and its help tag says why.
6. Open **Track Edges…** again: the picture has gone, and is asked for once more if you want it.
7. **Export Track Definition…** on a project driven there leaves the edges out, and says so.

Tests: `SatellitePictureUITests.testEdgesAreMeasuredOnAPictureThatIsNotKept`. Model: `MeasuringSourceTests`,
`MeasuringPictureTests`, `MeasuringPictureOnDiskTests`, `AerialPhotoPlanMeasuringTests`, `MeasuringLapsTests`, `TrackLibraryBundleTests`.
