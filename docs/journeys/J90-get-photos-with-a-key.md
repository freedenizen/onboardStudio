# J90 Get photos for a country that wants a key
*Source: #942 — Denmark, Finland and New Zealand give their aerial photos to anybody, but only with a free key of
one's own, so their circuits had none.*

1. Add a session driven at a circuit in one of the three to the Logbook, and choose the circuit in the sidebar. Its
   card says *Aerial photos of Denmark need a free key of your own*. **Track Edges…** says the same.
2. Press **Enter Key…**. Settings opens at **Keys for Aerial Photos**, with the cursor in the country's field and what
   entering a key means under it. **Get a free key from…** opens the publisher's own page.
3. Paste the key and press Return, or **Check Key**. Beside the field it says *The key works*, or that it was refused,
   or that nobody answered. The field says *A key is entered* and does not show it again.
4. The circuit of a session just added gets its photo by itself, with the publisher's credit on the card. For one that
   was in the Logbook before, press **Get Aerial Photo**.
5. If the publisher stops taking the key, the card says *refused your key* and has **Change Key…**. If the keychain
   does not give the key, the card says that, and **Get Aerial Photo** tries again.
6. **Remove Key** takes the key out of the keychain. The photos already there stay.

Tests: `AerialPhotoKeyUITests.testAKeyIsEnteredFromTheCardCheckedAndRemoved`. Model: `AerialPhotoKeyTests`,
`AerialPhotoKeysTests`, `AerialPhotoKeyedFetchTests`, `AerialPhotoPlanKeysTests`, `AerialPhotoKeyedSourceTests`.
