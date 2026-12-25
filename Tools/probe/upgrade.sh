#!/bin/bash
# Installs older versions of the app, fills them with data, then updates to this one: everything must still be there.
. Tools/probe/lib.sh
build_tests
HERE=$PWD
APP=build/Build/Products/Debug-iphonesimulator/GymLog.app
page=0

# kept LABEL: whether the person and everything they logged is on the phone, and whether the app would ask to set up again.
kept() {
  local home; home=$(xcrun simctl get_app_container "$SIM" com.surproductions.gymlog data)
  python3 - "$home" "$1" <<'PY' || FAILED=$((FAILED + 1))
import glob, plistlib, sqlite3, sys
home, label = sys.argv[1:]
try: d = plistlib.load(open(f"{home}/Library/Preferences/com.surproductions.gymlog.plist", "rb"))
except FileNotFoundError: d = {}
who = d.get("activePersonID", "")
stores = glob.glob(f"{home}/Library/Application Support/*.store")
n = {}
for s in stores:
    db = sqlite3.connect(s)
    for t in ("ZPERSON", "ZSESSION", "ZSETENTRY", "ZFOODENTRY", "ZWATERENTRY"):
        n[t[1:].lower()] = db.execute(f"select count(*) from {t}").fetchone()[0]
setup = not d.get("onboardingDone") and (not who or bool(d.get("onboardingInProgress")))
good = n == {"person": 1, "session": 40, "setentry": 120, "foodentry": 40, "waterentry": 40} and bool(who) and not setup
print("  setup:", {k: d.get(k) for k in ("onboardingDone", "onboardingInProgress")})
print(f"PROBE {'kept' if good else 'LOST SOMETHING'}, {label}: {n}, active person {'saved' if who else 'GONE'}, asks to set up: {setup}")
sys.exit(not good)
PY
}
# Builds 50 (from before there was setup: nothing says it was done), 106 and 146.
[ $# -gt 0 ] || set -- b00cd5f749 afbad17a52 cdc92b08f2
# Older ones can have expressions that this compiler gives up on after its usual time.
MORE_TIME="-Xfrontend -solver-expression-time-threshold=900 -Xfrontend -solver-scope-threshold=100000000 -Xfrontend -solver-trail-threshold=1000000000"
SIM=
for old in "$@"; do
  [ -z "$SIM" ] || xcrun simctl shutdown "$SIM"   # two at a time are too much for the Mac
  name=$(echo "$old" | tr '/' '-')
  SIM=$(make_sim "From $name")
  start_sim "$SIM"
  dir="$RUNNER_TEMP/old-$name"
  git worktree add -f "$dir" "$old" >/dev/null 2>&1 || { echo "No $old"; FAILED=$((FAILED + 1)); continue; }
  mkdir -p "$dir/SeedTests"
  cp Tools/probe/old/SeedTests.swift "$dir/SeedTests/"
  # The project's list of targets is the last thing in the file.
  cat >> "$dir/project.yml" <<'YML'

  SeedTests:
    type: bundle.unit-test
    platform: iOS
    sources:
      - path: SeedTests
    dependencies:
      - target: GymLog
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.surproductions.gymlog.seed
        GENERATE_INFOPLIST_FILE: YES
schemes:
  Seed:
    build:
      targets:
        GymLog: all
        SeedTests: [test]
    test:
      targets: [SeedTests]
YML
  log="$HERE/$LOGS/old-$name.log"
  (cd "$dir" && xcodegen generate >/dev/null \
    && xcodebuild -project GymLog.xcodeproj -scheme Seed -destination "platform=iOS Simulator,id=$SIM" ARCHS=arm64 \
         -derivedDataPath "$dir/build" CODE_SIGNING_ALLOWED=NO \
         OTHER_SWIFT_FLAGS="$MORE_TIME" test) > "$log" 2>&1 \
    || { echo "[from $old] couldn't fill the old version"; FAILED=$((FAILED + 1)); grep -aE "error:|failed" "$log" | sort -u | head -20; tail -15 "$log"; continue; }
  kept "$old, before the update"
  # The update itself, like on an iPhone: installed over the old one, then opened by hand (UI tests start with an empty app).
  xcrun simctl install "$SIM" "$APP" || { echo "[from $old] the update didn't install"; FAILED=$((FAILED + 1)); continue; }
  for tab in home workout progress food calendar; do
    page=$((page + 1))
    limit 240 xcrun simctl launch "$SIM" com.surproductions.gymlog -dbgOffline YES -dbgTab $tab >/dev/null || { echo "[from $old] didn't open on $tab"; FAILED=$((FAILED + 1)); }
    sleep 12
    shoot_sim "$SIM" $page "From $old: $tab"
    # (The whole list first: grep -q hangs up as soon as it finds the app, and that counted as an app that stopped.)
    running=$(xcrun simctl spawn "$SIM" launchctl list)
    [[ "$running" == *"UIKitApplication:com.surproductions.gymlog["* ]] || { echo "[from $old] the app stopped on $tab"; FAILED=$((FAILED + 1)); }
    xcrun simctl terminate "$SIM" com.surproductions.gymlog
    sleep 2
  done
  kept "$old, updated and opened"
  TEST_RUNNER_CHECK=upgrade run_tests "from $old" "$SIM" -only-testing:GymLogTests/AroundTheAppTests/testDataFromAnOlderVersion
  rm -rf "$dir/build"
done
finish
