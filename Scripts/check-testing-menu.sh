#!/bin/bash
# Checks that no menu of the app's Testing menu is too tall for a CI runner's screen (#1106).
#
#   Scripts/check-testing-menu.sh          check (Lint (fast) and the pre-commit hook)
#   Scripts/check-testing-menu.sh <file>   the same for another file (Scripts/test-check-testing-menu.sh)
#
# A runner's screen is 1,024 x 768 points and shows 671 points of a menu. A taller one scrolls, a click on a row
# past the fold does nothing, and the UI test that wanted that row fails after a run of 70 minutes as if the app were
# at fault (#655, #1098). A development Mac's screen is taller, so nobody sees it there. The heights here were
# measured on the runner: a row, or a submenu's title, is 24 points, a divider 11, and the menu adds 5 at each end.
#
# It reads the menu as `swift format` lays it out, by indentation, and takes three things at a menu's own level:
# Button("…") {, Menu("…") { and Divider(). Anything else there is an error: a row it cannot count is a row that
# nobody counts. Titles are given once in the whole menu, as `testing("…")` in the UI tests finds a row by its title.
set -euo pipefail
cd "$(dirname "$0")/.."

source=${1:-Sources/OnboardStudioApp/UITestCommands.swift}
[ -f "$source" ] || {
  echo "error: no $source — if the Testing menu has moved, name its file in Scripts/check-testing-menu.sh" >&2
  exit 1
}

awk -v limit=600 -v screen=671 -v row=24 -v divider=11 -v ends=10 -v file="$source" '
  function fail(text) { print "error: " text | "cat 1>&2"; failed = 1 }
  # What cannot be read ends the check: a count past it would be a guess.
  function unread(why) { fail(file ":" NR ": " why ": " line); broken = 1; exit }
  function start(name) { menus[++count] = name; rows[count] = dividers[count] = 0; return count }
  # The title in Button("…") or Menu("…"), or nothing when it is not one plain string.
  function title_of(text) {
    if (text !~ /^(Button|Menu)\("[^"\\]+"\) \{/) return ""
    sub(/^(Button|Menu)\("/, "", text)
    return substr(text, 1, index(text, "\"") - 1)
  }
  function add_row(title) {
    rows[menu]++
    if (title in seen) {
      fail("two items of the Testing menu are called \"" title "\" (lines " seen[title] " and " NR \
        "): testing(\"…\") finds a row by its title, so give one of them another")
    } else {
      seen[title] = NR
    }
  }

  # Holds menu number n to the limit.
  function judge(n,    height, said) {
    if (!rows[n]) { fail(menus[n] " has no rows: has the way it is written changed?"); return }
    height = ends + rows[n] * row + dividers[n] * divider
    said = menus[n] " has " rows[n] " rows and " dividers[n] " dividers, " height " points"
    if (height > limit) {
      fail(said ", and at most " limit " are allowed: a CI runner shows " screen " of a menu and a test cannot" \
        " click a row past them. Move rows to another submenu, or start a new one, in " file \
        "; testing(\"…\") finds a row wherever it is")
    } else {
      summary = summary "\n  " said ", room for " int((limit - height) / row) " more rows"
    }
  }

  {
    line = $0
    sub(/^ */, "", line)
    indent = length($0) - length(line)
  }
  line == "" || line ~ /^\/\// { next }

  line ~ /^CommandMenu\("Testing"\)/ {
    if (found++) unread("a second Testing menu")
    if (line !~ /\{$/) unread("cannot read the start of the Testing menu")
    base = indent
    top = menu = start("Testing")
    inside = 1
    next
  }
  !inside { next }

  indent <= base {
    if (line != "}") unread("expected the end of the Testing menu")
    inside = 0
    ended = 1
    next
  }

  {
    level = (menu == top) ? base + 4 : base + 8
    # The end of a submenu, back at the level of the rows of the top one.
    if (menu != top && indent == base + 4 && line == "}") { menu = top; next }
    # Inside the action of the row above, or its end. With no action open, a deeper line is of no row: it is refused
    # below, as it may be a row.
    if (open_action && (indent > level || (indent == level && line == "}"))) {
      if (indent == level) open_action = 0
      next
    }
    title = title_of(line)
    if (indent != level || open_action) {
      unread("cannot read this part of the menu")
    } else if (line == "Divider()") {
      dividers[menu]++
    } else if (title != "" && line ~ /^Button/) {
      add_row(title)
      open_action = (line !~ /\}$/)
    } else if (title != "" && line ~ /\{$/) {
      if (menu != top) {
        unread("a submenu inside a submenu, which the UI tests cannot reach")
      } else {
        add_row(title)
        menu = start("Testing ▸ " title)
      }
    } else {
      unread("cannot count this: only Button(\"…\") {, Menu(\"…\") { and Divider() go in the menu")
    }
  }

  END {
    if (broken) exit 1
    if (!found) {
      fail("found no CommandMenu(\"Testing\") in " file " — if it has moved, name its file in Scripts/check-testing-menu.sh")
    } else if (!ended) {
      fail(file ": the Testing menu has no end")
    }
    for (i = 1; i <= count && ended; i++) judge(i)
    if (failed) exit 1
    print "Testing menu OK, at most " limit " points a menu:" summary
  }
' "$source"
