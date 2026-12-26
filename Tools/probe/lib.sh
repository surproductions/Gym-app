#!/bin/bash
# Shared by the extra checks in this folder: builds the app and its tests, makes simulators, runs tests on them.
# Start one with the "probe" option of the Build IPA workflow ("regions", or several: "regions,clocks"; "tests:NAME+NAME"
# runs just those tests). They aren't part of a normal build: they take long, or need the Mac set up in a special way.
set -uo pipefail
LOGS=probe-logs
mkdir -p "$LOGS"
FAILED=0

# limit SECONDS COMMAND: stops it when it takes longer. Something that hangs would use up the job's two hours, and with it the
# log of everything that went well.
up() { python3 -c 'import time; print(int(time.monotonic()))'; }   # counts up whatever is done to the clock (see clocks.sh)
[ -f "$LOGS/.began" ] || up > "$LOGS/.began"
left() { echo $((6300 - $(up) + $(cat "$LOGS/.began"))); }   # seconds, with a quarter of an hour kept for the log
limit() { perl -e 'alarm shift; exec @ARGV or die' "$@"; }

# The newest iOS the simulator has for this Xcode.
RUNTIME=$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
major = sys.argv[1].split(".")[0]
found = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r["version"].split(".")[0] == major]
print(max(found, key=lambda r: [int(x) for x in r["version"].split(".")])["identifier"])' "$(xcrun --sdk iphonesimulator --show-sdk-version)")

# make_sim NAME [DEVICE]: a new, empty iPhone; prints its id.
make_sim() { xcrun simctl create "$1" "${2:-iPhone 17}" "$RUNTIME"; }

# calm: waits (5 minutes at most) until the Mac has got over starting a simulator. "Ready" comes long before that: with hundreds
# of things still waiting for their turn, opening the app can take longer than a test waits for it.
calm() {
  local since=$(up) load
  while load=$(python3 -c 'import os; print(int(os.getloadavg()[0]))'); [ "$load" -gt 40 ] && [ $(($(up) - since)) -lt 300 ]; do sleep 10; done
  echo "PROBE the simulator is ready, the Mac's load is $load after $(($(up) - since)) s more"
}

# start_sim ID: switches it on and waits until it's ready.
start_sim() { limit 120 xcrun simctl boot "$1" >/dev/null 2>&1; limit 300 xcrun simctl bootstatus "$1" >/dev/null 2>&1 || echo "PROBE the simulator took too long to start"; calm; }

# build_tests [xcodebuild options]: the app and its tests, unless they're there already, built the same way.
build_tests() {
  [ -f build/.probe ] && [ "$(cat build/.probe)" = "options: ${SCHEME:-} $*" ] && return
  xcodebuild -project GymLog.xcodeproj -scheme "${SCHEME:-GymLog}" -destination "generic/platform=iOS Simulator" ARCHS=arm64 \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO "$@" build-for-testing > "$LOGS/build.log" 2>&1 \
    || { echo "---- the build failed"; grep -E "error:" "$LOGS/build.log" | sort -u | head -60; tail -30 "$LOGS/build.log"; exit 1; }
  echo "options: ${SCHEME:-} $*" > build/.probe
}

# complaints LABEL SIMULATOR SECONDS: what iOS had to say about the app in its own log: state changed in the middle of drawing,
# two rows with the same ID, a database it couldn't read. In UI tests nobody else sees it: the app runs on its own there.
complaints() {
  limit 180 xcrun simctl spawn "$2" log show --last "$(($3 / 60 + 1))m" --style compact --predicate 'process == "GymLog" AND
    (subsystem == "com.apple.runtime-issues" OR ((messageType == error OR messageType == fault) AND
     (subsystem == "com.apple.SwiftUI" OR subsystem == "com.apple.coredata" OR subsystem == "com.apple.SwiftData" OR
      subsystem == "com.apple.UIKit" OR subsystem == "com.apple.Metal" OR subsystem == "com.apple.usernotifications")))' 2>/dev/null \
    | sed -E 's/^[0-9-]+ [0-9:.]+ +//; s/GymLog\[[0-9a-f:]+\] *//; s/0x[0-9a-f]+/0x…/g; s/[0-9A-F]{8}-[0-9A-F-]{27}/…/g' \
    | grep -vE '^Timestamp|^$' | cut -c1-400 | sort | uniq -c | sort -rn | head -25 | sed "s|^|[$1] COMPLAINT |"
}

# shoot_sim ID PAGE NAME: prints a simulator's screen the way the tests print theirs (see UITests/Gallery.swift).
shoot_sim() {
  xcrun simctl io "$1" screenshot --type=png "$LOGS/screen.png" >/dev/null 2>&1 || { echo "PROBE no picture of $3"; return; }
  sips -s format jpeg -s formatOptions 60 -Z 1300 "$LOGS/screen.png" --out "$LOGS/screen.jpg" >/dev/null
  echo "GALLERY name p$2 $3"
  base64 -i "$LOGS/screen.jpg" | tr -d '\n' | fold -w 3000 | awk -v p="$2" '{ print "GALLERY p" p " c" NR - 1 " " $0 }'
}

# run_tests LABEL SIMULATOR [xcodebuild options]: runs tests and shows what matters, each line with the label. For the Watch
# app's, set SCHEME and PLATFORM.
run_tests() {
  local label=$1 sim=$2; shift 2
  local most=${LIMIT:-2400} left=$(left)
  if [ "$left" -lt 120 ]; then echo "[$label] SKIPPED: no time left"; FAILED=$((FAILED + 1)); return 0; fi
  [ "$most" -gt "$left" ] && most=$left
  local log="$LOGS/$(echo "$label" | tr -c 'A-Za-z0-9\n' '-').log"
  local start=$SECONDS began; began=$(date +%s)
  local tag; tag=$(printf '%s' "$label" | sed 's/[&|\\]/\\&/g')   # safe to put into sed: names of places have slashes
  local busy="" watching="${log%.log}-busy.txt"
  if [ -n "${WATCH_APP:-}" ]; then rm -f "$watching"; python3 Tools/probe/busy.py "$watching" & busy=$!; fi
  limit "$most" xcodebuild -project GymLog.xcodeproj -scheme "${SCHEME:-GymLog}" -destination "platform=${PLATFORM:-iOS Simulator},id=$sim" ARCHS=arm64 \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO \
    -test-timeouts-enabled YES -default-test-execution-time-allowance "${PER_TEST:-180}" -maximum-test-execution-time-allowance "${MOST_PER_TEST:-600}" \
    "$@" test-without-building > "$log" 2>&1
  local code=$?
  if [ -n "$busy" ]; then kill "$busy" 2>/dev/null; wait "$busy" 2>/dev/null; fi
  # Xcode sometimes doesn't know a new simulator yet. No test has run then.
  if [ $code -eq 70 ] && [ -z "${AGAIN:-}" ] && grep -aq "Unable to find a device" "$log"; then
    echo "[$label] Xcode couldn't find the simulator: once more"
    sleep 20
    AGAIN=1 run_tests "$label" "$sim" "$@"
    return 0
  fi
  [ $code -eq 142 ] && echo "[$label] STOPPED: it was still going after $most s"
  # Screenshots first (they're long), then the results.
  grep -a "GALLERY" "$log" | sed "s|GALLERY name \(p[0-9]*\)|GALLERY name \1 $tag:|"
  grep -aE "Test Case .*(failed|skipped)|error:|Executed [0-9]+ test|PROBE|SCREEN |STEP |STALL" "$log" | sed "s|^|[$tag] |"
  # The last things a failed test did, and what the app was busy with.
  if [ $code -ne 0 ]; then
    awk '/ t = +[0-9.]+s/ { last[n++ % 25] = $0 } /Test Case .*started/ { n = 0; split("", last) }
         /Test Case .*failed/ { for (i = (n > 25 ? n - 25 : 0); i < n; i++) print last[i % 25] }' "$log" | cut -c1-220 | head -150 | sed "s|^|[$tag] DID |"
    [ -n "$busy" ] && sed "s|^|[$tag] BUSY |" "$watching"
  fi
  # A test that crashes never says "failed"; show why.
  grep -a -B4 -A40 -E "Fatal error|unexpected exit|Restarting after|EXC_|AddressSanitizer|ThreadSanitizer|runtime error" "$log" \
    | head -150 | sed "s|^|[$tag] |"
  # And where it crashed. (macOS takes a moment to write the report.)
  # A UI test only sees that the app is gone, so look after any failure.
  if [ $code -ne 0 ]; then
    sleep 15
    python3 Tools/probe/crashes.py "$label" "$began" || true
  fi
  # (The Watch's log is in the Watch. With the Mac's clock moved, "the last minutes" isn't when the tests ran.)
  [ -n "${PLATFORM:-}${NO_COMPLAINTS:-}" ] || complaints "$label" "$sim" $((SECONDS - start))
  echo "[$label] took $((SECONDS - start)) s, exit $code"
  [ $code -eq 0 ] || FAILED=$((FAILED + 1))
  return 0
}

finish() {
  echo "PROBE done: $FAILED failed"
  [ "$FAILED" -eq 0 ]
}
