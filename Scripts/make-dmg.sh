#!/usr/bin/env bash
# Packages dist/OnboardStudio.app into dist/OnboardStudio-<version>.dmg (requires create-dmg).
set -euo pipefail
cd "$(dirname "$0")/.."
APP=dist/OnboardStudio.app
[[ -d "$APP" ]] || { echo "Run Scripts/bundle-app.sh first" >&2; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
OUT="dist/OnboardStudio-$VERSION.dmg"
rm -f "$OUT"
command -v create-dmg >/dev/null || { echo "create-dmg not found: brew install create-dmg" >&2; exit 1; }
# hdiutil, which create-dmg drives, fails now and then on GitHub's macOS 27 image, in a different
# call each time ("create failed - No such file or directory", "detach failed", "Resource
# busy"): two runs of the v0.38.0 release ended there with the app already notarized. Measured
# after a build on that image, two attempts in ten failed, while macOS was unmounting the
# simulator runtimes' disk images; in a fresh job none in eleven did (#748). An attempt takes
# seconds and the build before it ten minutes, so it is tried again here rather than by running
# the job again.
ATTEMPTS="${DMG_ATTEMPTS:-5}"
for ((attempt = 1; attempt <= ATTEMPTS; attempt++)); do
  rm -f "$OUT" dist/rw.*.dmg
  if create-dmg \
    --volname "Onboard Studio $VERSION" \
    --window-size 540 380 \
    --icon-size 128 \
    --icon "OnboardStudio.app" 140 180 \
    --app-drop-link 400 180 \
    --no-internet-enable \
    "$OUT" "$APP" && [[ -s "$OUT" ]]; then
    break
  fi
  echo "create-dmg failed (attempt $attempt of $ATTEMPTS)" >&2
  # What a failed attempt left mounted would be in the way of the next.
  for volume in /Volumes/dmg.*; do
    [[ -d "$volume" ]] && hdiutil detach "$volume" -force >/dev/null 2>&1 || true
  done
  [[ $attempt -lt $ATTEMPTS ]] || { echo "No disk image after $ATTEMPTS attempts" >&2; exit 1; }
  sleep 5
done
if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  codesign --sign "$SIGNING_IDENTITY" --timestamp "$OUT"
fi
echo "Built $OUT"
