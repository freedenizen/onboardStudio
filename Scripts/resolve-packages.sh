#!/bin/bash
# Resolves the Xcode project's Swift packages into <derived-data>/SourcePackages, and says plainly
# when a download is what failed (#779).
#
#   resolve-packages.sh [--from-build] <derived-data>
#
# The project's remote packages are Sparkle, whose framework is a zip among GitHub's release
# assets, and swift-argument-parser, a git clone. A runner that cannot reach either one fails
# before a single test runs, and the log reads like a broken build. So `UI tests (build)` resolves
# them once, with this script, and hands its SourcePackages and the Package.resolved Xcode wrote
# to the shards with the products.
#
# --from-build   A UI test shard: use the packages the build handed over, without the network.
#                Only when they are not all there does it download them, and says so.
#
# Without the network, or with it, a resolution that fails is tried RESOLVE_TRIES times (3),
# waiting RESOLVE_WAIT seconds (20) and then twice as long each time, before the step fails with
# an error titled "Package download" that quotes the reason.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

from_build=false
if [ "${1:-}" = "--from-build" ]; then
  from_build=true
  shift
fi
derived=${1:?usage: resolve-packages.sh [--from-build] <derived-data>}
tries=${RESOLVE_TRIES:-3}
wait=${RESOLVE_WAIT:-20}
log=$(mktemp)
trap 'rm -f "$log"' EXIT

resolve() {
  xcodebuild -resolvePackageDependencies -project OnboardStudio.xcodeproj -scheme OnboardStudio \
    -derivedDataPath "$derived" "$@" >"$log" 2>&1
  local status=$?
  cat "$log"
  return "$status"
}

# xcodebuild's own reason, on one line: an annotation ends at the first newline. Its message
# continues on the indented lines below "xcodebuild: error:"; other "error:" lines in the log are
# plug-ins complaining, which they do on every run.
reason() {
  awk '/^xcodebuild: error:/ { on = 1; print; next } on && /^[[:space:]]/ { print; next } { on = 0 }' "$log" \
    | tr -s ' \n' ' ' | cut -c1-400
}

if [ "$from_build" = true ]; then
  # -disableAutomaticPackageResolution holds xcodebuild to the Package.resolved the build wrote,
  # and -skipPackageUpdates keeps it from asking the remotes for anything newer.
  if resolve -disableAutomaticPackageResolution -skipPackageUpdates; then
    echo "Packages: the build's, nothing downloaded."
    exit 0
  fi
  echo "::warning title=Package download::The packages from UI tests (build) were not complete, so this runner downloads them: $(reason)"
fi

for ((try = 1; try <= tries; try++)); do
  if resolve; then
    echo "Packages: downloaded (try $try of $tries)."
    exit 0
  fi
  if ((try < tries)); then
    echo "Resolving the packages failed (try $try of $tries); trying again in ${wait}s."
    sleep "$wait"
    wait=$((wait * 2))
  fi
done
echo "::error title=Package download::This runner could not resolve the Swift packages after $tries tries, so nothing was built or tested. xcodebuild said: $(reason) When that is a failed download, the network is at fault and not the change: rerun the failed job (#779)."
exit 1
