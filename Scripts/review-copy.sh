#!/usr/bin/env bash
# The copy of a release that the new-user review drives (docs/new-user-review.md). It has its own
# bundle identifier, whose preferences `make` empties and checks, and its own home folder, so its
# Logbook, track library and templates start empty too: the app behaves as it does for someone who
# has never run it, and the real app's settings and logbook are neither read nor written.
#
#   Scripts/review-copy.sh make   <version> <OnboardStudio.app | OnboardStudio-x.y.z.dmg>
#   Scripts/review-copy.sh stage  <version> <folder>...   # the data, as APFS clones: no bytes copied
#   Scripts/review-copy.sh launch <version>               # warns when saved window frames exist
#   Scripts/review-copy.sh info   <version>               # where things are; window frames in points
#   Scripts/review-copy.sh clean  <version>               # the copy, its home, its clones; notes stay
#
# Everything lives in $ONBOARD_REVIEW_DIR/v<version> (default ~/OnboardStudioReview), outside the
# checkout: Scripts/bundle-app.sh empties build/, and a worktree does not outlive its session.
# Compatible with the bash 3.2 that ships with macOS. Scripts/test-review-copy.sh sources it.
set -euo pipefail

REVIEW_ID=com.freedenizen.onboardstudio.review
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

usage() {
  sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

base=${ONBOARD_REVIEW_DIR:-$HOME/OnboardStudioReview}
home=""

set_version() {
  version=${1#v}
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Not a version: $version (want 0.37.0)" >&2; exit 64; }
  root="$base/v$version"
  app="$root/OnboardStudio.app"
  home="$root/home"
  data="$root/Track Days"
}

running() { pgrep -f "$app/Contents/MacOS/" >/dev/null 2>&1; }

# Every running review copy, one "pid executable" a line: by its bundle identifier, wherever it was
# launched from, and by path for any copy in the review folder, whatever its version (all of them
# share the one preferences domain). The real app has another identifier and lives elsewhere, so
# it is never matched.
running_copies() {
  local asn pid line
  {
    for asn in $(lsappinfo find "bundleid=$REVIEW_ID" 2>/dev/null | grep -o 'ASN:0x[0-9a-fA-F]*-0x[0-9a-fA-F]*-' || true); do
      pid=$(lsappinfo info -only pid "$asn" 2>/dev/null | tr -cd '0-9')
      [[ -z "$pid" ]] || echo "$pid $(ps -o comm= -p "$pid" 2>/dev/null || true)"
    done
    ps -axww -o pid=,comm= | while IFS= read -r line; do
      line=${line#"${line%%[![:space:]]*}"}
      case "${line#* }" in
        "$base"/*.app/Contents/MacOS/*) echo "$line" ;;
      esac
    done
  } | sort -u -n
}

# make and launch would start a copy that writes its preferences back over the ones just checked.
refuse_while_running() {
  local copies
  copies=$(running_copies)
  [[ -n "$copies" ]] || return 0
  {
    echo "A review copy ($REVIEW_ID) is running, and it would write its preferences back:"
    sed 's/^/  pid /' <<<"$copies"
    echo "Quit it (Onboard Studio ▸ Quit, or: osascript -e 'tell application id \"$REVIEW_ID\" to quit'), then run this again."
  } >&2
  exit 75
}

# What a preferences domain holds, as `defaults read` prints it; nothing when it is absent or empty.
# `preference_keys <id> -currentHost` reads the per-host domain.
preference_keys() {
  local out
  out=$(defaults ${2:+"$2"} read "$1" 2>/dev/null) || return 0
  [[ -n "$(tr -d '{}()[:space:]' <<<"$out")" ]] || return 0
  echo "$out"
}

# Every file that could hold the domain's preferences: the plist cfprefsd writes, the per-host one,
# a sandbox container's (the app is not sandboxed today, but an entitlement could change that) and
# one under the copy's own home, in case CFFIXED_USER_HOME ever reaches the preferences.
preference_files() {
  local id=$1 f
  for f in "$HOME/Library/Preferences/$id.plist" \
    "$HOME"/Library/Preferences/ByHost/"$id".*.plist \
    "$HOME/Library/Containers/$id/Data/Library/Preferences/$id.plist" \
    ${home:+"$home/Library/Preferences/$id.plist"}; do
    [[ ! -e "$f" ]] || echo "$f"
  done
}

# Fails, saying what is left and how to clear it, unless the domain is empty and has no file.
check_preferences_empty() {
  local id=$1 keys files
  keys=$(preference_keys "$id"; preference_keys "$id" -currentHost)
  files=$(preference_files "$id")
  [[ -n "$keys$files" ]] || return 0
  {
    echo "The preferences of $id are not empty, so the copy would not start as a first launch."
    if [[ -n "$keys" ]]; then
      echo "defaults read $id still gives:"
      head -n 20 <<<"$keys" | sed 's/^/  /'
    fi
    if [[ -n "$files" ]]; then
      echo "These files are still there:"
      sed 's/^/  /' <<<"$files"
    fi
    echo "Quit anything that uses $id, then clear it by hand:"
    echo "  defaults delete $id; defaults -currentHost delete $id"
    [[ -z "$files" ]] || echo "  rm the files above"
    echo "and check that 'defaults read $id' says the domain does not exist."
  } >&2
  return 1
}

# Empties the domain and removes its files, then checks. `defaults delete` goes first: cfprefsd
# keeps the domain in memory and would write a removed file back from it. Other work that uses
# the identifier (a test, a walk by hand) leaves tour-seen flags, a place in the Logbook and window
# frames behind, and a first launch on those is no first launch (#762).
clear_preferences() {
  local id=$1 keys files count f
  keys=$(preference_keys "$id"; preference_keys "$id" -currentHost)
  files=$(preference_files "$id")
  defaults delete "$id" >/dev/null 2>&1 || true
  defaults -currentHost delete "$id" >/dev/null 2>&1 || true
  if [[ -n "$files" ]]; then
    # A file that cannot be removed is left for the check below to name.
    while IFS= read -r f; do rm -f "$f" 2>/dev/null || true; done <<<"$files"
  fi
  check_preferences_empty "$id" || return 1
  if [[ -z "$keys$files" ]]; then
    echo "Preferences of $id: empty, nothing to clear"
  else
    # Top-level keys are the lines `defaults read` indents by exactly four spaces.
    count=$(grep -cE '^    [^ ]' <<<"$keys" || true)
    echo "Preferences of $id: cleared ${count:-0} leftover keys$([[ -z "$files" ]] || echo " and removed $(tr '\n' ' ' <<<"$files" | sed 's/ $//')")"
  fi
}

# Saved window frames are what a launch leaves behind; before a first launch there are none.
saved_window_frames() { preference_keys "$REVIEW_ID" | grep 'NSWindow Frame' || true; }

make_copy() {
  [[ $# -eq 1 ]] || usage
  local source=$1 mount=""
  [[ -e "$source" ]] || { echo "No such file: $source" >&2; exit 66; }
  [[ ! -e "$app" ]] || { echo "$app exists already: Scripts/review-copy.sh clean $version first" >&2; exit 73; }
  refuse_while_running
  clear_preferences "$REVIEW_ID" || exit 73
  mkdir -p "$root" "$home"

  if [[ "$source" == *.dmg ]]; then
    # What Gatekeeper makes of the download is the first thing a new user meets, and it can only
    # be asked of the file as published — before anything below changes the app inside it.
    {
      echo "## $(basename "$source")"
      spctl --assess --type open --context context:primary-signature --verbose=2 "$source" 2>&1 || true
      xcrun stapler validate "$source" 2>&1 || true
    } > "$root/install-check.txt"
    mount=$(mktemp -d)
    hdiutil attach -nobrowse -readonly -quiet -mountpoint "$mount" "$source"
    source=$(find "$mount" -maxdepth 1 -name '*.app' | head -1)
    if [[ -z "$source" ]]; then
      hdiutil detach -quiet "$mount"
      echo "No app in the disk image" >&2
      exit 65
    fi
    {
      echo "## $(basename "$source")"
      spctl --assess --type execute --verbose=2 "$source" 2>&1 || true
      xcrun stapler validate "$source" 2>&1 || true
    } >> "$root/install-check.txt"
  fi

  ditto "$source" "$app"
  if [[ -n "$mount" ]]; then
    hdiutil detach -quiet "$mount"
    rmdir "$mount" 2>/dev/null || true
  fi

  # The entitlements have to be read before the identifier changes: that edit breaks the seal.
  local entitlements="$root/entitlements.plist" sign=(codesign --force --sign -)
  codesign -d --entitlements - --xml "$app" > "$entitlements" 2>/dev/null || true
  [[ -s "$entitlements" ]] && sign+=(--entitlements "$entitlements")
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $REVIEW_ID" "$app/Contents/Info.plist"
  # Ad hoc and without the hardened runtime, so the frameworks inside keep the signatures they
  # shipped with and still load.
  "${sign[@]}" "$app" 2>&1 | grep -v 'replacing existing signature' || true
  codesign --verify --strict "$app"

  local short
  short=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
  [[ "$short" == "$version" ]] || echo "warning: the app says it is $short, not $version" >&2
  echo "Review copy of $short at $app"
  [[ ! -f "$root/install-check.txt" ]] || { echo "Gatekeeper on the download:"; sed 's/^/  /' "$root/install-check.txt"; }
}

stage_data() {
  [[ $# -ge 1 ]] || usage
  mkdir -p "$data"
  local folder name device
  for folder in "$@"; do
    [[ -d "$folder" ]] || { echo "Not a folder: $folder" >&2; exit 66; }
    name=$(basename "$folder")
    [[ ! -e "$data/$name" ]] || { echo "Already staged: $name" >&2; continue; }
    # cp -c quietly copies in full when it cannot clone, and a day of video is tens of gigabytes.
    device=$(df "$data" | awk 'NR == 2 { print $1 }')
    if [[ "$(stat -f %d "$folder")" != "$(stat -f %d "$data")" ]] || ! mount | grep -q "^$device on .*(apfs"; then
      echo "$folder is not on the same APFS volume as $data, so it cannot be cloned." >&2
      echo "Set ONBOARD_REVIEW_DIR to a folder on the volume the data is on." >&2
      exit 73
    fi
    cp -Rc "$folder" "$data/$name"
    echo "Staged $name ($(find "$data/$name" -type f ! -name .DS_Store | wc -l | tr -d ' ') files)"
  done
}

launch() {
  [[ -d "$app" ]] || { echo "No review copy: Scripts/review-copy.sh make $version <app or dmg>" >&2; exit 66; }
  refuse_while_running
  # The script cannot tell a first launch from a later one, so it warns rather than refuses.
  local frames
  frames=$(saved_window_frames)
  if [[ -n "$frames" ]]; then
    {
      echo "warning: $REVIEW_ID has saved window frames, so this is not a first launch."
      echo "If it is meant to be one, quit, run clean and make again. The frames:"
      sed 's/^/  /' <<<"$frames"
    } >&2
  fi
  # -didMigrateFromOverlayGen stops LegacyMigration copying the real settings of the app's former
  # name into the empty preferences. No -uiTesting: the real panels, tour and menus are the point.
  open -n "$app" --env "CFFIXED_USER_HOME=$home" --args -didMigrateFromOverlayGen YES
  echo "Launched $REVIEW_ID with its home at $home"
}

info() {
  echo "Review folder   $root"
  echo "App             $app$([[ -d "$app" ]] || echo ' (not made)')"
  echo "Home            $home"
  echo "Data            $data"
  echo "Preferences     $REVIEW_ID"
  echo "Running         $(running && echo yes || echo no)"
  # Window sizes for a finding come from here, in points, never from the pixels of a screenshot.
  local frames
  frames=$(saved_window_frames)
  echo "${frames:-No saved window frames yet}"
}

clean() {
  if running; then
    osascript -e "tell application id \"$REVIEW_ID\" to quit" >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      running || break
      sleep 1
    done
    ! running || { echo "The review copy is still running: quit it, then clean again" >&2; exit 75; }
  fi
  # The copy exports the project file types; left registered, a stale path can claim them.
  [[ ! -d "$app" ]] || "$LSREGISTER" -u "$app" >/dev/null 2>&1 || true
  defaults delete "$REVIEW_ID" >/dev/null 2>&1 || true
  rm -rf "$HOME/Library/Preferences/$REVIEW_ID.plist" \
    "$HOME/Library/Saved Application State/$REVIEW_ID.savedState" \
    "$HOME/Library/Caches/$REVIEW_ID" \
    "$HOME/Library/HTTPStorages/$REVIEW_ID"
  rm -rf "$app" "$home" "$data" "$root/entitlements.plist"
  echo "Removed the review copy, its home and the staged data. What is left in $root:"
  ls -1 "$root" 2>/dev/null || true
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] || return 0

[[ $# -ge 2 ]] || usage
command=$1
set_version "$2"
shift 2

case "$command" in
  make) make_copy "$@" ;;
  stage) stage_data "$@" ;;
  launch) launch ;;
  info) info ;;
  clean) clean ;;
  *) usage ;;
esac
