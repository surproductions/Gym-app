#!/bin/bash
# The app the way it's given out: optimized, and without the switches for tests. The other checks use the version for testing.
#   release:new    someone new sets it up and does their first workout, on an iPhone that has never had it
#   release:tests  the app's own tests, optimized too (these do need the switches)
. Tools/probe/lib.sh
[ $# -gt 0 ] || set -- new tests
for what in "$@"; do
  case $what in
    new)
      # Without the switches the app would talk to its real servers. Here they can't be reached, like in a gym's basement.
      grep -ohE 'https://[a-zA-Z0-9.-]+' ./*.swift | sort -u | sed 's#https://#127.0.0.1 #' | sudo tee -a /etc/hosts
      sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
      # Only the taps: the other tests need the version for testing.
      grep -q '^schemes:' project.yml || cat >> project.yml <<'YML'
schemes:
  AsGivenOut:
    build:
      targets:
        GymLog: all
        GymLogUITests: [test]
    test:
      config: Release
      targets: [GymLogUITests]
YML
      xcodegen generate >/dev/null
      SCHEME=AsGivenOut build_tests -configuration Release
      SIM=$(make_sim "New")
      start_sim "$SIM"
      SCHEME=AsGivenOut TEST_RUNNER_CHECK=release TEST_RUNNER_GALLERY_FROM=700 run_tests "as given out" "$SIM" -configuration Release \
        -only-testing:GymLogUITests/FirstLaunchUITests/testSettingUpAndTheFirstWorkout ;;
    tests)
      OPTIMIZED=(-configuration Release ENABLE_TESTABILITY=YES SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG)
      build_tests "${OPTIMIZED[@]}"
      SIM=$(make_sim "Optimized")
      start_sim "$SIM"
      TEST_RUNNER_GALLERY_FROM=800 run_tests "optimized" "$SIM" "${OPTIMIZED[@]}" -only-testing:GymLogTests -skip-testing:GymLogTests/ScreenshotTests ;;
    *) echo "No part called $what"; FAILED=$((FAILED + 1)) ;;
  esac
done
finish
