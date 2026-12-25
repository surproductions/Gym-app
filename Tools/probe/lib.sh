#!/bin/bash
# Shared by the extra checks in this folder: builds the app and its tests, makes simulators, runs tests on them.
# Start one with the "probe" option of the Build IPA workflow ("regions", or several: "regions,clocks"; "tests:NAME+NAME"
# runs just those tests). They aren't part of a normal build: they take long, or need the Mac set up in a special way.
set -uo pipefail
LOGS=probe-logs
mkdir -p "$LOGS"
FAILED=0

# The newest iOS the simulator has for this Xcode.
RUNTIME=$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
major = sys.argv[1].split(".")[0]
found = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r["version"].split(".")[0] == major]
print(max(found, key=lambda r: [int(x) for x in r["version"].split(".")])["identifier"])' "$(xcrun --sdk iphonesimulator --show-sdk-version)")

# make_sim NAME [DEVICE]: a new, empty iPhone; prints its id.
make_sim() { xcrun simctl create "$1" "${2:-iPhone 17}" "$RUNTIME"; }

# start_sim ID: switches it on and waits until it's ready.
start_sim() { xcrun simctl boot "$1" >/dev/null 2>&1; xcrun simctl bootstatus "$1" >/dev/null 2>&1; }

# build_tests [xcodebuild options]: the app and its tests, unless they're there already, built the same way.
build_tests() {
  [ -f build/.probe ] && [ "$(cat build/.probe)" = "options: $*" ] && return
  xcodebuild -project GymLog.xcodeproj -scheme GymLog -destination "generic/platform=iOS Simulator" ARCHS=arm64 \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO "$@" build-for-testing > "$LOGS/build.log" 2>&1 \
    || { echo "---- the build failed"; grep -E "error:" "$LOGS/build.log" | sort -u | head -60; tail -30 "$LOGS/build.log"; exit 1; }
  echo "options: $*" > build/.probe
}

# run_tests LABEL SIMULATOR [xcodebuild options]: runs tests and shows what matters, each line with the label.
run_tests() {
  local label=$1 sim=$2; shift 2
  local log="$LOGS/$(echo "$label" | tr -c 'A-Za-z0-9\n' '-').log"
  local start=$SECONDS
  xcodebuild -project GymLog.xcodeproj -scheme GymLog -destination "platform=iOS Simulator,id=$sim" ARCHS=arm64 \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 600 \
    "$@" test-without-building > "$log" 2>&1
  local code=$?
  # Screenshots first (they're long), then the results.
  grep -a "GALLERY" "$log" | sed "s/GALLERY name \(p[0-9]*\)/GALLERY name \1 $label:/"
  grep -aE "Test Case .*(failed|skipped)|error:|Executed [0-9]+ test|PROBE|SCREEN |STEP |STALL" "$log" | sed "s/^/[$label] /"
  # A test that crashes never says "failed"; show why.
  grep -a -B4 -A40 -E "Fatal error|unexpected exit|Restarting after|EXC_|AddressSanitizer|ThreadSanitizer|runtime error" "$log" \
    | head -150 | sed "s/^/[$label] /"
  echo "[$label] took $((SECONDS - start)) s, exit $code"
  [ $code -eq 0 ] || FAILED=$((FAILED + 1))
  return 0
}

finish() {
  echo "PROBE done: $FAILED failed"
  [ "$FAILED" -eq 0 ]
}
