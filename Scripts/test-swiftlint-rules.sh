#!/bin/bash
# The cases for `call_shadowed_by_own_constant` in .swiftlint.yml, run by CI's Lint job and by the
# pre-commit hook when either file is staged. The rule stands in for a compiler that CI does not
# have: the weekly CodeQL scan builds with Swift 6.3, which refuses a constant named like the
# function its own initialiser calls inside a closure (#914, #1013). A pattern that no longer
# matches passes everything, and the next one to notice would be the scan.
#
# SWIFTLINT names the binary to run, when it is not the one on the PATH.
set -euo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)
swiftlint=${SWIFTLINT:-swiftlint}
rule=call_shadowed_by_own_constant

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Sources"
cp "$scripts/../.swiftlint.yml" "$work/"

# Each case is a file of its own, so that one run of SwiftLint answers for them all.
names=()
expected=()
add() { # add <refused|allowed> <name>, with the Swift on standard input
  { echo "func example() {"; cat; echo "}"; } >"$work/Sources/case${#names[@]}.swift"
  expected+=("$1")
  names+=("$2")
}

add refused "a constant (#1013)" <<'SWIFT'
    let lineUps = before.logbookClip.map { lineUps(ofSession: $0.sessionID) }
SWIFT
add refused "a condition (#1013)" <<'SWIFT'
    if let definition = tracks.flatMap({ definition(for: entry, in: $0) }) { use(definition) }
SWIFT
add refused "a condition that goes on from the line before" <<'SWIFT'
    guard let entry,
        let definition = tracks.flatMap({ definition(for: entry, in: $0) })
    else { return }
SWIFT
add refused "a closure over several lines, with a type" <<'SWIFT'
    let laps: [Lap] = sessions.flatMap { session in
        let first = session.first
        return laps(of: session, from: first)
    }
SWIFT
add allowed "the call through self" <<'SWIFT'
    let lineUps = before.logbookClip.map { self.lineUps(ofSession: $0.sessionID) }
SWIFT
add allowed "the call through Self" <<'SWIFT'
    if let definition = tracks.flatMap({ Self.definition(for: entry, in: $0) }) { use(definition) }
SWIFT
add allowed "a direct call, which Swift 6.3 builds" <<'SWIFT'
    let tracks = tracks()
SWIFT
add allowed "a closure bound by a condition and called in its body" <<'SWIFT'
    if let action = button.action {
        action(button)
    }
SWIFT
add allowed "the same, as a condition's second line" <<'SWIFT'
    if let button,
        let action = button.action {
        action(button)
    }
SWIFT
add allowed "a function whose name only ends the same" <<'SWIFT'
    let laps = sessions.map { wholelaps(of: $0) }
SWIFT

# SwiftLint exits with an error when it finds something, as it should here; when it cannot run at
# all it finds nothing, and the refused cases fail below.
report=$(cd "$work" && "$swiftlint" lint --quiet --no-cache --only-rule "$rule" 2>&1) || true

failures=0
for i in "${!names[@]}"; do
  found=allowed
  if grep -q "/case$i\.swift:.*($rule)" <<<"$report"; then found=refused; fi
  if [ "$found" = "${expected[$i]}" ]; then
    echo "ok    ${names[$i]}"
  else
    echo "FAIL  ${names[$i]}: $found, not ${expected[$i]}"
    failures=$((failures + 1))
  fi
done
if [ "$failures" -gt 0 ]; then
  echo "$failures failed; SwiftLint said:" >&2
  echo "$report" >&2
  exit 1
fi
echo "SwiftLint rules OK: ${#names[@]} cases."
