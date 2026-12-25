#!/bin/bash
# Installs older versions of the app, fills them with data, then updates to this one: everything must still be there.
. Tools/probe/lib.sh
build_tests
HERE=$PWD
# The version on the main branch, and two that were given out as builds 106 and 146.
[ $# -gt 0 ] || set -- origin/main afbad17a52 cdc92b08f2
for old in "$@"; do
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
         -derivedDataPath "$dir/build" CODE_SIGNING_ALLOWED=NO test) > "$log" 2>&1 \
    || { echo "[from $old] couldn't fill the old version"; FAILED=$((FAILED + 1)); grep -aE "error:|failed" "$log" | sort -u | head -20; tail -15 "$log"; continue; }
  TEST_RUNNER_CHECK=upgrade run_tests "from $old" "$SIM" -only-testing:GymLogTests/AroundTheAppTests/testDataFromAnOlderVersion
  TEST_RUNNER_CHECK=upgrade TEST_RUNNER_GALLERY_FROM=$((GALLERY_FROM = ${GALLERY_FROM:-0} + 10)) \
    run_tests "from $old, on screen" "$SIM" -only-testing:GymLogUITests/AroundTheAppUITests/testAfterAnUpdate
  rm -rf "$dir/build"
done
finish
