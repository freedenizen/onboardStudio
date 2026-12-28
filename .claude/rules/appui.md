---
paths:
  - "Sources/OnboardStudioApp/**/*.swift"
  - "project.yml"
---

# App UI: a native, premium Mac utility

**Onboard Studio should feel like a utility Apple shipped.** Follow the
[Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/).
That is the standard for every UI change, not a polish pass at the end — a control that works but
does not belong on a Mac is not finished.

The rest of this file is what that means here, and the places this app has got it wrong before.
`docs/ux-checklist.md` is the same standard as questions to ask of a finished screen, each with
its source; the new-user review holds every release to it, so ask them before the review does.

## Use the platform, don't reinvent it

- **Standard controls first.** `Form`, `Section`, `LabeledContent`, `Picker`, `Toggle`, `Stepper`,
  `TextField`. A hand-rolled control has to earn its place against the one the user already knows.
- **System metrics.** No hard-coded font sizes, paddings or row heights where a semantic one
  exists: `.font(.body)`, `.font(.caption)`, default spacing, `.formStyle(.grouped)`. Fixed
  numbers are for layout the content genuinely fixes, such as the column widths of a table.
- **Semantic colour.** `.primary`, `.secondary`, `.tint`, `Color.accentColor`, the standard
  materials. Never a literal grey for "dim text". Dark mode and Increase Contrast must both work
  without a second code path.
- **SF Symbols** for iconography, with a weight and scale that match the text beside them.

## Structure

- **Sheet, window or popover** is a real decision. A sheet for a modal task belonging to one
  document; a window for something the user leaves open beside their work (the attribute table);
  a popover for a short, dismissible aside. Do not use a sheet because it was easier to reach.
- **Windows are restorable and sized sensibly**: `defaultSize`, a `minWidth`/`minHeight` the
  content actually needs, and state that survives a relaunch. Remember that CI runs on a
  1024×768 screen (`.claude/rules/uitests.md`) — a window that cannot fit there cannot be tested.
- **The inspector is a column, not a page.** Anything needing three columns or a long scroll
  belongs somewhere else; #192 was exactly this mistake.
- **Menus mirror the app's verbs.** Every action reachable by mouse has a menu item where a user
  would look for it, with the standard shortcut when one exists.

## Behaviour

- **Everything is undoable**, through the document's undo manager, with a name that reads in the
  Edit menu: "Change Attribute Mapping", not "Edit".
- **Never block the main thread.** Long work is async with determinate progress where the length
  is knowable, and the window stays usable.
- **Destructive and irreversible actions confirm**; everything else just happens and can be undone.
- **Commit text fields on submit or on losing focus**, not per keystroke, or one typed word becomes
  twenty undo steps.

## Saying what is going on

- **Empty states explain and offer a way forward** — `ContentUnavailableView` with a real
  description, never a blank pane.
- **A control that defers says what it defers to.** "Automatic" alone is a word; `Automatic (kPa)`
  is an answer. This app has got this wrong twice (#187, #196), both times by showing the setting
  instead of the value in force.
- **Errors are in the user's language**, say what to do next, and never show a raw `Error`
  description or a file path the user did not choose.
- **Help tags** on anything whose label cannot carry the whole meaning.
- **A help button lands on the page about its control**, not on its chapter: add a `GuideTopic`
  case, open it with `HelpLinks.openGuide(at:)`, and put `<!-- help-topic -->` above the guide's
  heading so the help book gives it a page of its own. Help Viewer opens a page at its top and
  never scrolls to an anchor inside it, so a chapter's anchor lands on the chapter's first line
  (#839); the tests fail on a topic without the mark.
- **A toolbar button at the far end shows no help tag.** A button or menu that a flexible space
  pushes to the toolbar's trailing end does not light up under the pointer and shows no help tag,
  whatever it is given (`.help`, an AppKit `toolTip`, an identified toolbar): macOS 26.7. That is
  where `.primaryAction`, `.automatic` and `.confirmationAction` go in a window with a title or a
  centred item, and anything after a `ToolbarItem { Spacer() }`. The same button at the leading
  end (`.navigation`) or in the centre beside the view picker (`.principal`, `.status`) shows its
  tag, with the title in place; a segmented picker shows its own anywhere. Measured with one
  button at each placement in the Coaching window (#733). So the editor has
  `.windowToolbarStyle(.expanded)`, under which its buttons start at the leading edge (#707); the
  Logbook's buttons sit together before its search field and show theirs; Coaching and Replay
  keep their buttons beside the view picker as `.principal` items. #707 took the title for the cause: it
  only decided where the buttons went, and taking it out of the Coaching window changed nothing.
  No test can see a help tag, so rest a pointer on a new toolbar's buttons.

## Accessibility is not optional

- Every control has a label that makes sense read aloud, and an accessibility identifier for the
  UI tests. Decorative images are hidden from VoiceOver.
- Full keyboard access: tab order follows reading order, focus is visible, Escape and Return do
  what they should in a sheet.
- Honour Reduce Motion, Reduce Transparency and Increase Contrast.
- A toolbar `Menu` is read by its **symbol's name** ("gauge.with.dots.needle.33percent") unless it
  has its own `.accessibilityLabel`; a `Label` inside it is not enough (#153). That modifier sets
  the menu's label only. Once SwiftUI updates the menu — its items or its help change, a first
  import refreshes the toolbar — the rebuilt control also has a *title*, taken from the symbol
  ("Share" for `square.and.arrow.up`), and a tool that reads titles gets that. Give the menu
  `Label(toolbarMenu:systemImage:)`, which names the symbol itself, as well as the modifier; a
  UI test holds both names to it with `expectMenu(_:isNamed:)` (#691).
- **An icon-only `Menu` in a view takes no `.accessibilityLabel`.** On macOS 27 that modifier
  made the menu's label its symbol's name — "go down" for `chevron.down` — from the start,
  whatever the label view was; and a bare `Image` as the label also made its title the symbol's
  name once SwiftUI rebuilt the menu ("Go Down", which macOS 26.7 shows from the start). What held
  on both, measured with each candidate on CI's macOS 27 (#769): `Label("Columns for RPM",
  systemImage: "chevron.down")` with `.labelStyle(.iconOnly)` and **no** modifier — the label is
  empty and the title is the Label's words, before and after a rebuild. `Menu(_:systemImage:)`
  and an image named with `.accessibilityLabel` did not, with the menu's modifier kept. Toolbar
  menus are another case (above). Every icon-only menu in a view is built this way (Cars in the
  Logbook, Configurations at This Circuit, Change Course, Picture Tools, the column menus); hold a
  new one to `expectMenu(_:isNamed:)`, which reads both names.
- A `TextField` whose label is hidden (`.labelsHidden()`), or whose title is only the hint
  inside it, has **no name** in the accessibility tree: VoiceOver reads "edit text". Give it
  `.accessibilityLabel` with the word shown beside it (#673). A `Picker` keeps its label when
  hidden, but a row of them needs one that tells them apart ("Session of <clip>").
- **One source for a control's name.** A label hidden with `.labelsHidden()` *and* an
  `.accessibilityLabel` are read out together, "Opacity, Opacity" (#1025, #1028): a slider, picker,
  colour well, date picker or stepper does it anywhere, a text field in a `Form`, a toggle never.
  So a picker or a well has its full name as its hidden label and no modifier; a text field or a
  slider has an empty title (`""`, or no label) and the modifier. The hint of a field in a form is
  its `prompt:`; as the title it is drawn beside the field as a second label (#457, #1026). Hold a
  new one to `expect(_:isNamedOnce:)`. Measured on macOS 26.7.
- **An empty label is no name.** `Picker("", …)` is read as its value alone, with or without
  `.labelsHidden()`, unless a form row puts words beside it (#1030). A text field's hint is no
  name either, and goes once something is typed. An `NSTextField` in an alert needs
  `setAccessibilityLabel`. `AccessibilityUITests` does not report text fields, so hold a new one
  to `expect(_:isNamedOnce:)`.
- `underPageBackgroundColor` is mid-grey in the light appearance; secondary text on it fails
  contrast. The timeline ruler did (#153).
- A drawn `NSView` (the preview) is invisible to VoiceOver until it returns
  `accessibilityChildren`, and AppKit holds those weakly: keep the elements alive on the view.
- On macOS 27 a `Text` with `.textSelection(.enabled)` goes on telling VoiceOver the words it was
  first given after they change on screen: use `SelectableText` for selectable words that change.
  A row combined with `.accessibilityElement(children: .combine)` leaves selectable text out, so
  give the row its `.accessibilityLabel` (#509).
- On macOS 27 a click on a SwiftUI `Table` row selects it without giving the table the keyboard,
  so ⌘⌫ and the arrow keys go elsewhere. `TableClick(onRow:)` behind the table sets its focus on
  a click; watching the selection misses a click on the row already selected (#509).
- Text scales; nothing clips at the largest accessibility sizes that a Mac offers.

## Polish that makes it feel bought rather than built

- Alignment across a form: labels on one axis, controls on another. `Grid` or `LabeledContent`
  rather than eyeballed padding.
- Consistent terminology with the user guide. An *attribute* is an attribute everywhere — in the
  UI, the menus, the docs and the release notes.
- Title case for buttons, as macOS uses it, in Apple's title style: short articles, conjunctions
  and prepositions stay lowercase (**Go to Segment**, **Open the User Guide**). Menu items, window
  titles, toolbar labels and undo action names are title case too, so a command reads the same as
  a button and in the menu bar. Checkbox and toggle labels, descriptions and help tags stay
  sentence case, as they do in Apple's own apps.
- No jargon from the codebase in the interface: the user has never heard of a `ChannelRole`.
