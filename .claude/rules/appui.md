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
- **A title in the toolbar's row silences the toolbar's help tags.** In a window whose title
  shares a row with its toolbar, no button to the title's right lights up under the pointer or
  shows its help tag, whatever the button is given (`.help`, an AppKit `toolTip`, an identified
  toolbar): seen in the editor, in a bare `Window` and in a twenty-line app, on macOS 26.7 (#707).
  A window with toolbar buttons and a title uses `.windowToolbarStyle(.expanded)`, as the editor
  does, or takes the title out (`.toolbar(removing: .title)`), as the Logbook does. Under an
  expanded toolbar the buttons start at the leading edge, and stay there: one pushed to the far
  end with a `ToolbarItem { Spacer() }` loses its hover again. No test can see a help tag, so
  rest a pointer on a new toolbar's buttons.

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
  UI test holds both names to it with `expectToolbarMenu(_:isNamed:)` (#691).
- A `TextField` whose label is hidden (`.labelsHidden()`), or whose title is only the hint
  inside it, has **no name** in the accessibility tree: VoiceOver reads "edit text". Give it
  `.accessibilityLabel` with the word shown beside it (#673). A `Picker` keeps its label when
  hidden, but a row of them needs one that tells them apart ("Session of <clip>").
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
