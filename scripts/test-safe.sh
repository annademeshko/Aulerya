#!/bin/bash
# Only fixture UI tests and unit tests; never real-library or destructive tests.
set -euo pipefail

if [[ $# -ne 1 || ! "$1" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]; then
  echo "Usage: bash scripts/test-safe.sh SIMULATOR_UDID" >&2
  exit 2
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
udid="$1"
xcrun simctl list devices available -j | python3 -c 'import json,sys; devices=json.load(sys.stdin)["devices"]; assert any(d["udid"].lower()==sys.argv[1].lower() and d.get("isAvailable") for ds in devices.values() for d in ds), "Not an available simulator"' "$udid"

mkdir -p "$root/.qa"
qa="$(mktemp -d "$root/.qa/safe-tests.XXXXXX")"
echo "Local test evidence: $qa"
tests=(
  testAccessibilityDecisionControls
  testRepeatPassKeepsReviewAndRestartsVideos
  testCoreAccessibilityAudit
  testLargeTextProfileAndAlbums
  testHomeReviewAndDirectBack
  testAlbumCardsHaveEqualHeight
  testFoldersAlbumsAndProfile
  testPeriodFilterAndSwipeAlignment
  testFixtureLibraryAndSortingFlow
  testTutorialReplayAndMonthAchievement
  testBackFromSwipeScreenByPhysicalTap
  testMediaNavigationAndReview
  testScanStopAndBack
  testNativeSettingsAndVideoSwipe
)
selection=(-only-testing:TidyFeatureTests)
for test in "${tests[@]}"; do
  selection+=("-only-testing:TidyUITests/TidyUITests/$test")
done
xcodebuild -workspace Tidy.xcworkspace -scheme Tidy -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$qa/DerivedData" -resultBundlePath "$qa/safe.xcresult" \
  -parallel-testing-enabled NO "${selection[@]}" CODE_SIGNING_ALLOWED=NO test \
  | tee "$qa/test.log"
