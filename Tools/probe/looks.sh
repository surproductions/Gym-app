#!/bin/bash
# Screenshots of the main screens the way some people have them: the biggest text, bold text and more contrast, the smallest
# iPhone, another region. "looks" for all of them, or "looks:bigtext+small".
. Tools/probe/lib.sh
build_tests
[ $# -gt 0 ] || set -- bigtext small thai
page=0
shoot() {   # shoot LABEL SIMULATOR [xcodebuild options]
  local label=$1 sim=$2; shift 2
  TEST_RUNNER_GALLERY_FROM=$page run_tests "$label" "$sim" "$@" -only-testing:GymLogTests/ScreenshotTests
  page=$((page + 1000))
}
for look in "$@"; do
  case $look in
    bigtext)
      SIM=$(make_sim "Big text"); start_sim "$SIM"
      xcrun simctl ui "$SIM" content_size accessibility-extra-extra-extra-large
      shoot "biggest text" "$SIM" ;;
    largetext)
      SIM=$(make_sim "Large text"); start_sim "$SIM"
      xcrun simctl ui "$SIM" content_size extra-extra-extra-large
      shoot "large text" "$SIM" ;;
    small)
      SIM=$(make_sim "Small" "iPhone SE (3rd generation)"); start_sim "$SIM"
      shoot "small iPhone" "$SIM" ;;
    smallsetup)   # The setup of a new iPhone, on the smallest one.
      SIM=$(make_sim "Small" "iPhone SE (3rd generation)"); start_sim "$SIM"
      WATCH_APP=1 run_tests "small iPhone, setup" "$SIM" -only-testing:GymLogUITests/FirstLaunchUITests ;;
    smalltaps)   # Every button the UI tests use must be reachable on the smallest one too. (The ones that go wrong first.)
      SIM=$(make_sim "Small" "iPhone SE (3rd generation)"); start_sim "$SIM"
      WATCH_APP=1 run_tests "small iPhone, setup" "$SIM" -only-testing:GymLogUITests/FirstLaunchUITests
      LIMIT=5400 run_tests "small iPhone, tapping" "$SIM" -only-testing:GymLogUITests -skip-testing:GymLogUITests/FirstLaunchUITests \
        -skip-testing:GymLogUITests/RandomTapsUITests -skip-testing:GymLogUITests/AccessibilityUITests ;;
    contrast)
      SIM=$(make_sim "Contrast"); start_sim "$SIM"
      xcrun simctl ui "$SIM" increase_contrast enabled
      shoot "more contrast" "$SIM" ;;
    thai)
      SIM=$(make_sim "Thailand"); start_sim "$SIM"
      TEST_RUNNER_TZ=Asia/Bangkok shoot "Thailand" "$SIM" -testLanguage en -testRegion TH ;;
    *) echo "No look called $look"; FAILED=$((FAILED + 1)) ;;
  esac
done
finish
