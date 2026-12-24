#!/usr/bin/env bash
# Tests the whole app on this Mac, against a private copy of our servers with made-up people:
#   run.sh                      runs every test in WholeAppTests.swift
#   run.sh testConfirmDevice    runs only this one
# It says for each test whether it passed, and ends with an error if one didn't. What a failed test left behind, with a
# video and logs, stays in a folder that it names.
#
# It needs Xcode, XcodeGen and what server/server.sh needs.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
HERE=SENS/Tests/WholeApp
RESULTS="${SENS_TEST_RESULTS:-$(mktemp -d)}"
SIMULATOR=
tests="${*:-$(sed -n 's/^ *func \(test[A-Za-z]*\)().*/\1/p' $HERE/WholeAppTests.swift)}"

main() {
  trap clean_up EXIT
  mkdir -p "$RESULTS"

  echo "Starting the private server"
  "$HERE/server/server.sh" start "$RESULTS/server"
  prepare_simulator
  build

  local test failed=0
  for test in $tests; do
    run "$test" || failed=$((failed + 1))
  done

  if [ "$failed" -gt 0 ]; then
    echo "$failed failed. More about it is in $RESULTS"
    exit 1
  fi
}

# English, because the tests look for some buttons by their text. It has to be set before the first start.
prepare_simulator() {
  echo "Preparing a simulator"
  SIMULATOR="$(xcrun simctl create "SENS whole app" "${SENS_TEST_DEVICE:-iPhone 17}")"
  local preferences="$HOME/Library/Developer/CoreSimulator/Devices/$SIMULATOR/data/Library/Preferences"
  mkdir -p "$preferences"
  defaults write "$preferences/.GlobalPreferences.plist" AppleLanguages -array en
  defaults write "$preferences/.GlobalPreferences.plist" AppleLocale en_GB
  xcrun simctl bootstatus "$SIMULATOR" -b >/dev/null
  xcrun simctl keychain "$SIMULATOR" add-root-cert "$RESULTS/server/ca.pem"
  # Otherwise iOS explains sliding on the first keyboard it shows.
  xcrun simctl spawn "$SIMULATOR" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl shutdown "$SIMULATOR"
}

build() {
  echo "Building the app"
  xcodegen --quiet
  if ! xcodebuild build-for-testing -scheme IntegrationTests -destination "id=$SIMULATOR" \
    -skipMacroValidation -skipPackagePluginValidation >"$RESULTS/build.log" 2>&1; then
    grep ' error: ' "$RESULTS/build.log" | sort -u | head -20 || tail -20 "$RESULTS/build.log"
    echo "The app doesn't build. The whole log is $RESULTS/build.log"
    exit 1
  fi
}

# Each test gets its own copy of the simulator, because the keychain and the browser outlive the app.
run() {
  local test="$1" log="$RESULTS/$1.log" passed=yes copy
  copy="$(xcrun simctl clone "$SIMULATOR" "SENS $test")"
  xcrun simctl bootstatus "$copy" -b >/dev/null
  SECONDS=0
  xcodebuild test-without-building -scheme IntegrationTests -destination "id=$copy" -only-testing:"IntegrationTests/WholeAppTests/$test" \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -collect-test-diagnostics never \
    -resultBundlePath "$RESULTS/$test.xcresult" >"$log" 2>&1 || passed=no
  xcrun simctl delete "$copy"

  # A test that Xcode doesn't find counts as passed there.
  if [ "$passed" = yes ] && grep -q "Test Case .*$test.* passed" "$log"; then
    echo "passed  $test (${SECONDS} s)"
  else
    echo "FAILED  $test (${SECONDS} s): $(reason "$log")"
    return 1
  fi
}

reason() {
  sed -n 's/^.*: error: -\[[^]]*\] : //p' "$1" | head -1 | grep . || echo "it didn't run, see $1"
}

clean_up() {
  local status=$?
  "$HERE/server/server.sh" stop "$RESULTS/server" || true
  if [ -n "$SIMULATOR" ]; then xcrun simctl delete "$SIMULATOR" || true; fi
  if [ "$status" = 0 ] && [ -z "${SENS_TEST_RESULTS:-}" ]; then rm -rf "$RESULTS"; fi
}

main
