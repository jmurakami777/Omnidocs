#!/bin/bash
# Runs tests in one simulator.
# test_app.sh <action of xcodebuild> <simulator> <suffix for the names of the results> <options that choose tests>
# Writes to $OUT: test<suffix>.log, tests<suffix>.json and what the tests themselves publish.
set -o pipefail
ACTION=$1 DEVICE=$2 SUFFIX=$3
shift 3
LOG="$OUT/test$SUFFIX.log"

run() { # <action> <suffix> <options>
  TEST_RUNNER_SAMPLE_DIR="$OUT" xcodebuild "$1" -project OmniDocs.xcodeproj -scheme OmniDocs \
    -destination "id=$DEVICE" -derivedDataPath build-test -enableCodeCoverage YES \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 600 \
    -resultBundlePath "result$2.xcresult" CODE_SIGNING_ALLOWED=NO "${@:3}" 2>&1 \
    | tee -a "$LOG" | grep -E "error:|✘|✔|Test run with|passed|failed|TEST"
  local code=$?
  xcrun xcresulttool get test-results tests --path "result$2.xcresult" > "$OUT/tests$2.json"
  return $code
}

.github/scripts/watch_app.sh "$LOG" "$OUT" "${SUFFIX:--iphone}" &
xcrun simctl bootstatus "$DEVICE" -b
# One test types Korean letters.
xcrun simctl spawn "$DEVICE" defaults write -g AppleKeyboards -array \
  "en_US@sw=QWERTY;hw=Automatic" "ko_KR@sw=Korean;hw=Automatic"
# Without this, iOS makes a list of its own at the first start.
xcrun simctl spawn "$DEVICE" defaults write -g AppleKeyboardsExpanded -int 1
# Apple's introduction to its keyboard would cover half of the screen.
xcrun simctl spawn "$DEVICE" defaults write com.apple.keyboard.preferences \
  DidShowContinuousPathIntroduction -bool true
# iOS reads the list of keyboards only when it starts.
xcrun simctl shutdown "$DEVICE"
xcrun simctl bootstatus "$DEVICE" -b
run "$ACTION" "$SUFFIX" "$@" && exit
grep -q "failed to initialize for UI testing" "$LOG" || exit 1

# Apple's tool for screen tests has not started, so none of them ran. They get one more chance. A test that failed
# does not.
echo "::warning::The screen tests did not start. Second try."
xcrun simctl shutdown "$DEVICE"
xcrun simctl bootstatus "$DEVICE" -b
SCREENS=()
for option in "$@"; do
  case "$option" in -only-testing:OmniDocsUITests*) SCREENS+=("$option") ;; esac
done
run test-without-building "$SUFFIX-again" "${SCREENS[@]:--only-testing:OmniDocsUITests}" || exit 1
python3 .github/scripts/check_tests.py "$OUT/tests$SUFFIX.json" "$OUT/tests$SUFFIX-again.json" "" > /dev/null
