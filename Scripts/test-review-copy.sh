#!/bin/bash
# Checks for Scripts/review-copy.sh that need no built app (#762): `make` empties the review copy's
# preferences and checks them, names whatever it cannot clear, and refuses while a review copy is
# running; `launch` finds saved window frames. Sources the script for its functions.
#
# It works on a preferences domain of its own, not on the review copy's, so running it in the
# middle of a review clears nothing of the review's, and it removes the domain and its temporary
# folder when it ends. macOS only: it needs `defaults` and cfprefsd.
set -euo pipefail
scripts=$(cd "$(dirname "$0")" && pwd)

if [ "$(uname)" != Darwin ]; then
  echo "skipped: needs macOS (defaults, cfprefsd)"
  exit 0
fi

work=$(mktemp -d)
id="com.freedenizen.onboardstudio.review.selftest$$"
fake_pid=""
cleanup() {
  [ -z "$fake_pid" ] || kill "$fake_pid" 2>/dev/null || true
  defaults delete "$id" >/dev/null 2>&1 || true
  defaults -currentHost delete "$id" >/dev/null 2>&1 || true
  chflags -R nouchg "$work" 2>/dev/null || true
  rm -rf "$work" "$HOME/Library/Preferences/$id.plist"
  rm -f "$HOME"/Library/Preferences/ByHost/"$id".*.plist
}
trap cleanup EXIT

export ONBOARD_REVIEW_DIR="$work/review"
# shellcheck source=Scripts/review-copy.sh
source "$scripts/review-copy.sh"
REVIEW_ID=$id
set_version 9.8.7

failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() {
  printf 'FAIL  %s\n' "$1"
  [ -z "${2:-}" ] || printf '%s\n' "$2" | head -n 15 | sed 's/^/        /'
  failures=$((failures + 1))
}
domain_gone() { ! defaults read "$id" >/dev/null 2>&1 && ! defaults -currentHost read "$id" >/dev/null 2>&1; }

# 1. A key written through cfprefsd, as other work leaves one, is cleared from the cache and the
#    disk, and the line says so.
defaults write "$id" probe -bool YES
out=$(clear_preferences "$id" 2>&1) && status=0 || status=$?
if [ "$status" -eq 0 ] && domain_gone && [ ! -e "$HOME/Library/Preferences/$id.plist" ] \
  && grep -q 'cleared 1 leftover keys' <<<"$out"; then
  pass "a planted key is cleared from cfprefsd and the disk"
else
  fail "a planted key is cleared from cfprefsd and the disk" "status $status: $out"
fi

# 2. Nothing there: one line that says so.
out=$(clear_preferences "$id" 2>&1) && status=0 || status=$?
if [ "$status" -eq 0 ] && grep -q 'empty, nothing to clear' <<<"$out"; then
  pass "empty preferences are reported as empty"
else
  fail "empty preferences are reported as empty" "status $status: $out"
fi

# 3. The per-host domain is cleared too.
defaults -currentHost write "$id" probe -bool YES
out=$(clear_preferences "$id" 2>&1) && status=0 || status=$?
if [ "$status" -eq 0 ] && domain_gone && grep -q 'cleared 1 leftover keys' <<<"$out"; then
  pass "a per-host key is cleared"
else
  fail "a per-host key is cleared" "status $status: $out"
fi

# 4. A plist that cfprefsd does not know of (here, one under the copy's own home) is found and
#    removed.
mkdir -p "$home/Library/Preferences"
plist="$home/Library/Preferences/$id.plist"
plutil -create xml1 "$plist"
plutil -insert probe -bool YES "$plist"
out=$(clear_preferences "$id" 2>&1) && status=0 || status=$?
if [ "$status" -eq 0 ] && [ ! -e "$plist" ] && grep -q "removed $plist" <<<"$out"; then
  pass "a leftover plist file is removed and named"
else
  fail "a leftover plist file is removed and named" "status $status: $out"
fi

# 5. What cannot be cleared stops it, naming what is left and how to clear it.
plutil -create xml1 "$plist"
chflags uchg "$plist"
out=$(clear_preferences "$id" 2>&1) && status=0 || status=$?
if [ "$status" -ne 0 ] && grep -q "$plist" <<<"$out" && grep -q 'defaults delete' <<<"$out"; then
  pass "a file that cannot be removed fails the check, which names it"
else
  fail "a file that cannot be removed fails the check, which names it" "status $status: $out"
fi
chflags nouchg "$plist"
rm -f "$plist"

# 6. Saved window frames, the tell of an earlier launch, are found for launch's warning.
defaults write "$id" "NSWindow Frame Logbook" "100 100 900 600 0 0 1710 1107 "
frames=$(saved_window_frames)
if grep -q 'NSWindow Frame Logbook' <<<"$frames"; then
  pass "saved window frames are found"
else
  fail "saved window frames are found" "$frames"
fi
defaults delete "$id" >/dev/null 2>&1 || true
frames=$(saved_window_frames)
if [ -z "$frames" ]; then pass "no frames, no warning"; else fail "no frames, no warning" "$frames"; fi

# 7. A running copy in the review folder is found and refused, by its pid and path; the same
#    executable elsewhere (the real app, say) is not. A re-signed copy of sleep stands in for it.
fake() {
  local path="$1/OnboardStudio.app/Contents/MacOS/OnboardStudio"
  mkdir -p "${path%/*}"
  cp /bin/sleep "$path"
  codesign --force --sign - "$path" 2>/dev/null
  echo "$path"
}
outside=$(fake "$work/elsewhere")
"$outside" 30 &
fake_pid=$!
sleep 0.3
if ! grep -q "$outside" <<<"$(running_copies)" && (refuse_while_running) >/dev/null 2>&1; then
  pass "the same app outside the review folder is not taken for a review copy"
else
  fail "the same app outside the review folder is not taken for a review copy" "$(running_copies)"
fi
kill "$fake_pid" 2>/dev/null || true
wait "$fake_pid" 2>/dev/null || true

inside=$(fake "$root")
"$inside" 30 &
fake_pid=$!
sleep 0.3
out=$( (refuse_while_running) 2>&1) && status=0 || status=$?
if [ "$status" -eq 75 ] && grep -q "pid $fake_pid $inside" <<<"$out" && grep -q 'Quit it' <<<"$out"; then
  pass "a running review copy is refused, by pid and path"
else
  fail "a running review copy is refused, by pid and path" "status $status: $out"
fi
kill "$fake_pid" 2>/dev/null || true
wait "$fake_pid" 2>/dev/null || true
fake_pid=""

if [ "$failures" -gt 0 ]; then
  echo "$failures failed" >&2
  exit 1
fi
echo "all passed"
