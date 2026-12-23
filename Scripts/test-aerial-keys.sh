#!/bin/bash
# Asks the real publishers of aerial photos with your own keys (#951): whether each takes its key, and
# whether a small picture comes back and can be read. One line for each; a key is never printed.
#
#   Scripts/test-aerial-keys.sh               # Denmark, Finland and New Zealand
#   Scripts/test-aerial-keys.sh --companies   # Mapbox and MapTiler too
#
# These are the only runs that ask: ONBOARD_AERIAL_ASK=1, which this sets for its one `swift test`, is what has the
# tests look for keys at all. They read the keys themselves, from ONBOARD_AERIAL_KEY_* or from
# ~/.config/onboard-studio/aerial-photo-keys.env (ONBOARD_AERIAL_KEYS_FILE names another). This script does not
# read that file and puts nothing of it in the environment.
#
# Mapbox's and MapTiler's terms allow requests a person asks for and no automated ones. --companies is you
# asking: do not put it in a loop, a hook or CI.
set -euo pipefail
cd "$(dirname "$0")/.."

ask="${ONBOARD_AERIAL_ASK_COMPANIES:-}"
case "${1:-}" in
  "") ;;
  --companies) ask=1 ;;
  *)
    echo "usage: $0 [--companies]" >&2
    exit 2
    ;;
esac

swift build --build-tests
status=0
# The slash keeps out the suites beside it in the file, which ask nobody.
said="$(ONBOARD_AERIAL_ASK=1 ONBOARD_AERIAL_ASK_COMPANIES="$ask" \
  swift test --skip-build --filter 'MediaKitTests\.RealAerialKeysTests/' 2>&1)" || status=$?

echo
line() { # the publisher, and its test
  local found
  found="$(sed -n "s/^aerial key, $1: //p" <<<"$said" | head -1)"
  if [ -z "$found" ]; then
    found="$(sed -n "s/^.*Test $2() skipped: \"\(.*\)\".*$/skipped (\1)/p" <<<"$said" | head -1)"
  fi
  echo "$1: ${found:-nothing was said; the tests may not have run}"
}
line Denmark denmark
line Finland finland
line "New Zealand" newZealand
line Mapbox mapbox
line MapTiler mapTiler
exit "$status"
