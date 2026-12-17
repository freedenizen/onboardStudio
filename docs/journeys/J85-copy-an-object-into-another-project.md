# J85 Copy an object into another place or another project
*Source: #893 — Edit ▸ Cut, Copy, Paste and Duplicate stood dimmed with an object selected, so an
object finished in one project had to be built again in the next, or carried over as a style and
placed by hand. Keynote and Pages are the reference for what a copy keeps.*

1. Select an object (or several) in the sidebar or on the picture, and choose **Edit ▸ Copy**
   (⌘C). A locked object is copied too.
2. **Edit ▸ Paste** (⌘V) adds the copy on top of the others, selected and unlocked, a little down
   and to the right of the original; a second paste steps on again rather than stacking. It is one
   step of **Edit ▸ Undo** (*Undo Paste Speedometer*). **Edit ▸ Paste** is dimmed while the
   pasteboard holds no objects.
3. **Edit ▸ Duplicate** (⌘D) does both at once (*Undo Duplicate Speedometer*), and leaves the
   pasteboard as it was.
4. **Edit ▸ Cut** (⌘X) copies and removes what Delete would; a locked object stays. Pasted back,
   the object returns to where it was.
5. Open another project and **Edit ▸ Paste**. The copy draws as it did and reads this project's
   data: a channel this file has not got is replaced by the one it has for the same thing, as a
   template's objects are; an image comes with its file; the old project's segments do not follow.
6. While a field of the inspector is being typed in, **Edit ▸ Copy** copies its text, not the
   object.

Tests: `GroupLockUITests.testCopyPasteCutAndDuplicateAnObject`,
`GroupLockUITests.testCopyInATextFieldCopiesTheText`. Model: `CopiedObjectsTests`.
