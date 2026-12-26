#!/bin/bash
# The Watch app on a simulated Watch paired with a simulated iPhone: what's logged on the Watch must be on the iPhone, and the
# other way round. (Only while both are on: simulators don't have the queue for later.)
. Tools/probe/lib.sh
LIMIT=900
build_tests
xcodebuild -project GymLog.xcodeproj -scheme GymLogWatch -destination "generic/platform=watchOS Simulator" ARCHS=arm64 \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build-for-testing > "$LOGS/watch-build.log" 2>&1 \
  || { echo "---- the Watch app's tests don't build"; grep -E "error:" "$LOGS/watch-build.log" | sort -u | head -40; tail -20 "$LOGS/watch-build.log"; exit 1; }

# The newest watchOS there is, and the newest Watch it can be.
read -r WATCH_RUNTIME WATCH_TYPE <<< "$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
found = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "watchOS"]
if found:
    newest = max(found, key=lambda r: [int(x) for x in r["version"].split(".")])
    watches = [d["identifier"] for d in newest["supportedDeviceTypes"] if "Series" in d["name"]]
    print(newest["identifier"], sorted(watches, key=lambda i: [int(p) if p.isdigit() else 0 for p in i.split("-")])[-1])')"
[ -n "${WATCH_TYPE:-}" ] || { echo "PROBE this Mac has no simulated Watch"; xcrun simctl list runtimes; exit 1; }
echo "PROBE Watch: $WATCH_TYPE, $WATCH_RUNTIME"
PHONE=$(make_sim "Phone")
WATCH=$(xcrun simctl create "Watch" "$WATCH_TYPE" "$WATCH_RUNTIME")
PAIR=$(xcrun simctl pair "$WATCH" "$PHONE")
limit 120 xcrun simctl pair_activate "$PAIR"
start_sim "$PHONE"
start_sim "$WATCH"
xcrun simctl list pairs

ID=com.surproductions.gymlog
APP=build/Build/Products/Debug-iphonesimulator/GymLog.app
limit 300 xcrun simctl install "$PHONE" "$APP"
limit 300 xcrun simctl install "$WATCH" "$APP/Watch/GymLogWatch.app"
open_phone() { limit 120 xcrun simctl launch "$PHONE" $ID -dbgOffline YES -autoRest NO -restFullScreen NO -onboardingDone YES ${LINK:+-dbgLink "$LINK"} "$@" >/dev/null; sleep 8; }
phone_data() { sqlite3 "$(xcrun simctl get_app_container "$PHONE" $ID data)/Library/Application Support/default.store" "$1"; }

# link: what each app said about the link, and what iOS did.
link() {
  local sim
  for sim in "$PHONE" "$WATCH"; do
    echo "---- the link, seen from $([ "$sim" = "$PHONE" ] && echo the iPhone || echo the Watch)"
    limit 120 xcrun simctl spawn "$sim" log show --last 15m --style compact --predicate 'subsystem == "gymlog.link"' 2>/dev/null | cut -c1-260 | tail -40
    limit 120 xcrun simctl spawn "$sim" log show --last 15m --style compact --predicate 'subsystem == "com.apple.wcd" OR subsystem == "com.apple.WatchConnectivity"' 2>/dev/null \
      | grep -iE "gymlog|error|install|pair" | cut -c1-260 | tail -40
  done
}
sent() { xcrun simctl spawn "$PHONE" log show --last 3m --style compact --predicate 'subsystem == "gymlog.link"' 2>/dev/null | grep " sent " >/dev/null; }   # (not -q: hanging up early counts as a failure)
LINK=
open_phone -dbgReset YES
if ! sent; then
  # An iPhone often doesn't notice a Watch app that was put there by itself. After starting both again it may.
  for sim in "$WATCH" "$PHONE"; do limit 120 xcrun simctl shutdown "$sim"; done
  start_sim "$PHONE"; start_sim "$WATCH"
  open_phone
  for i in $(seq 1 9); do sent && break; sleep 5; done
fi
if sent; then
  echo "PROBE over Apple's link"
else
  echo "PROBE the iPhone says there's no Watch app, so not over Apple's link: the same messages go through files"
  link | head -30
  LINK=$(mktemp -d /tmp/gymlog-link.XXXXXX)
  xcrun simctl terminate "$PHONE" $ID
  open_phone -dbgReset YES
fi
export TEST_RUNNER_LINK=$LINK
shoot_sim "$PHONE" 900 "iPhone, before"
SCHEME=GymLogWatch PLATFORM="watchOS Simulator" TEST_RUNNER_GALLERY_FROM=920 \
  run_tests "on the Watch" "$WATCH" -only-testing:GymLogWatchUITests/WatchAppUITests/test1LoggingOnTheWatch
shoot_sim "$PHONE" 901 "iPhone, after logging on the Watch"
LOGGED=$(grep -ao "PROBE sets logged on the Watch: [0-9]*" "$LOGS/on-the-Watch.log" | grep -o "[0-9]*$" | head -1)
SETS=$(phone_data "select count(*) from ZSETENTRY"); WATER=$(phone_data "select count(*) || ' drinks, ' || cast(sum(ZOUNCES) as int) || ' oz' from ZWATERENTRY")
WORKOUTS=$(phone_data "select count(*) || ' workouts, ' || sum(ZENDEDAT is null) || ' going' from ZSESSION")
echo "PROBE on the iPhone now: $SETS sets, $WATER, $WORKOUTS"
TURNED=$(grep -ao "PROBE weight on the Watch: [0-9.]*" "$LOGS/on-the-Watch.log" | grep -o "[0-9.]*$" | head -1)
ARRIVED=$(phone_data "select group_concat(distinct ZWEIGHT) from ZSETENTRY")
python3 -c 'import sys; sys.exit(float(sys.argv[1]) != float(sys.argv[2]))' "${TURNED:-none}" "$ARRIVED" 2>/dev/null \
  || { echo "PROBE FAILED: ${TURNED:-nothing} was set with the crown, the iPhone has $ARRIVED"; FAILED=$((FAILED + 1)); }
[ "$SETS" = "${LOGGED:-none}" ] || { echo "PROBE FAILED: ${LOGGED:-no} sets were logged on the Watch"; FAILED=$((FAILED + 1)); }
[ "$WATER" = "2 drinks, 24 oz" ] || { echo "PROBE FAILED: the Watch added 2 drinks, 24 oz"; FAILED=$((FAILED + 1)); }
[ "$WORKOUTS" = "1 workouts, 1 going" ] || { echo "PROBE FAILED: the Watch started one workout"; FAILED=$((FAILED + 1)); }

TEST_RUNNER_CHECK=watch TEST_RUNNER_GALLERY_FROM=940 \
  run_tests "on the iPhone" "$PHONE" -only-testing:GymLogUITests/AroundTheAppUITests/testAfterLoggingOnTheWatch
link
open_phone
SCHEME=GymLogWatch PLATFORM="watchOS Simulator" TEST_RUNNER_GALLERY_FROM=960 \
  run_tests "back on the Watch" "$WATCH" -only-testing:GymLogWatchUITests/WatchAppUITests/test2WhatTheIPhoneDid
link
finish
