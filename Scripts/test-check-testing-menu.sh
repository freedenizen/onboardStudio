#!/bin/bash
# The cases for Scripts/check-testing-menu.sh, run by Lint (fast) and by the pre-commit hook when either script or
# the menu is staged. A check that has stopped reading the menu would pass everything, which nothing else notices.
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
menu="$work/Menu.swift"

# rows <count> <indent> <name>: that many rows, every other one with an action of several lines.
rows() {
  local n pad
  pad=$(printf '%*s' "$2" '')
  for n in $(seq 1 "$1"); do
    if [ $((n % 2)) -eq 0 ]; then
      printf '%s// What the row is for, { with a brace.\n' "$pad"
      printf '%sButton("%s %s") {\n%s    if let editor {\n%s        editor.add()\n%s    }\n%s}\n' \
        "$pad" "$3" "$n" "$pad" "$pad" "$pad" "$pad"
    else
      printf '%sButton("%s %s") { editor?.set { $0.car = "Miata" } }\n' "$pad" "$3" "$n"
    fi
  done
}
# testing_menu: a file with a Testing menu that holds what comes in, as swift format lays it out.
testing_menu() {
  {
    printf 'struct UITestCommands: Commands {\n    var body: some Commands {\n        CommandMenu("Testing") {\n'
    cat
    printf '        }\n    }\n\n    private func add(data name: String) {}\n}\n'
  } >"$menu"
}
submenu() {
  printf '            Menu("%s") {\n' "$1"
  cat
  printf '            }\n'
}

status=0
count=0
wrong() {
  echo "error: $1" >&2
  sed 's/^/    /' "$work/said" >&2
  status=1
}
# passes <case> [<words it must say>]
passes() {
  count=$((count + 1))
  Scripts/check-testing-menu.sh "$menu" >"$work/said" 2>&1 || { wrong "$1: failed"; return; }
  grep -qF -- "${2:-OK}" "$work/said" || wrong "$1: did not say \"$2\""
}
# fails <case> <words it must say>
fails() {
  count=$((count + 1))
  if Scripts/check-testing-menu.sh "$menu" >"$work/said" 2>&1; then wrong "$1: passed"; return; fi
  grep -qF -- "$2" "$work/said" || wrong "$1: did not say \"$2\""
}
divider='            Divider()'

# Under the limit, and at it: 24 rows, and a divider's height between them.
{ rows 3 12 Top; echo "$divider"; rows 5 16 Sub | submenu More; rows 2 12 Last; } | testing_menu
passes "a small menu" "Testing has 6 rows and 1 dividers, 165 points, room for 18 more"
passes "its submenu" "Testing ▸ More has 5 rows and 0 dividers, 130 points, room for 19 more"
{ rows 24 12 Top; echo "$divider"; } | testing_menu
passes "a full menu" "Testing has 24 rows and 1 dividers, 597 points, room for 0 more"

# Over it: by a row, by a divider, by a submenu's title, and in a submenu.
rows 25 12 Top | testing_menu
fails "a row too many" "Testing has 25 rows and 0 dividers, 610 points, and at most 600"
{ rows 24 12 Top; echo "$divider"; echo "$divider"; } | testing_menu
fails "a divider too many" "Testing has 24 rows and 2 dividers, 608 points"
{ rows 24 12 Top; rows 1 16 Sub | submenu More; } | testing_menu
fails "a submenu's title too many" "Testing has 25 rows"
{ rows 3 12 Top; rows 25 16 Sub | submenu More; } | testing_menu
fails "a submenu too tall" "Testing ▸ More has 25 rows"

# One title twice, and a row with a submenu's.
{ rows 3 12 Row; rows 1 16 Row | submenu More; } | testing_menu
fails "one title twice" 'are called "Row 1"'
{ rows 3 12 Top; rows 1 16 Sub | submenu "Top 2"; } | testing_menu
fails "a row called as a submenu is" 'are called "Top 2"'

# What it cannot read.
{ rows 3 12 Top; rows 2 20 Deep | submenu Inner | sed 's/^            \([M}]\)/                \1/' | submenu More; } |
  testing_menu
fails "a submenu in a submenu" "a submenu inside a submenu"
for item in 'ForEach(names, id: \.self) { Button($0) {} }' 'Button(name) {}' 'Button("Row \(n)") {}' \
  'Toggle("Row", isOn: $on)' 'MoreRows()' 'if editor != nil {' 'Button(' '#if DEBUG'; do
  { rows 2 12 Top; echo "            $item"; rows 1 12 Last; } | testing_menu
  fails "$item" "cannot count this"
  { rows 2 12 Top; { rows 1 16 Sub; echo "                $item"; } | submenu More; } | testing_menu
  fails "$item in a submenu" "cannot count this"
done
# A row deeper than its menu's others, which belongs to no action: after a row of one line, and after one of several.
for item in 'Button("Row") { add() }' 'Button("Row") {' 'Menu("Row") {' 'Divider()' '.disabled(true)'; do
  for before in 1 2; do
    { rows $before 12 Top; echo "                $item"; rows 1 12 Last; } | testing_menu
    fails "$item, too deep after $before" "cannot read this part of the menu"
    { rows 2 12 Top; { rows $before 16 Sub; echo "                    $item"; } | submenu More; } | testing_menu
    fails "$item, too deep in a submenu after $before" "cannot read this part of the menu"
  done
done
# The same words inside a row's action are the action's own.
{ printf '            Button("Top") {\n                Button("Inner") { add() }\n                Divider()\n            }\n'; } |
  testing_menu
passes "a button in an action" "Testing has 1 rows and 0 dividers"
: | testing_menu
fails "an empty menu" "Testing has no rows"
{ rows 2 12 Top; : | submenu More; } | testing_menu
fails "an empty submenu" "Testing ▸ More has no rows"
echo 'struct UITestCommands: Commands {}' >"$menu"
fails "no menu" 'found no CommandMenu("Testing")'
: >"$menu"
fails "an empty file" 'found no CommandMenu("Testing")'
rows 2 12 Top | testing_menu
head -5 "$menu" >"$work/cut" && mv "$work/cut" "$menu"
fails "a menu cut short" "has no end"
rm "$menu"
fails "no file" "error: no $menu"

[ "$status" -eq 0 ] && echo "Testing menu check OK: $count cases."
exit "$status"
