#!/bin/bash
# The app's own tests on phones set to other places: other calendars, decimal commas, 24-hour clocks, weeks that start on
# another day, zones a quarter of an hour off. The language stays English, the only one the app has.
# regions.sh [TH DE …]: just these, otherwise all.
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Region")
start_sim "$SIM"
# The logic (quick). The screens open in each place too, since that's where dates and numbers are written.
TESTS=()
for t in EdgeCaseTests BackupCompatibilityTests CalorieBalanceTests CardClockTests ClockTests DamagedDataTests FinishFlowTests \
         LoadKindTests NextExerciseTests OnboardingTests PhaseOneTests SessionStaleTests WorkoutNudgeTests \
         AllScreensTests/testTabsOpen AllScreensTests/testOtherScreensOpen; do
  TESTS+=("-only-testing:GymLogTests/$t")
done
for place in "TH Asia/Bangkok" "DE Europe/Berlin" "SA Asia/Riyadh" "NP Asia/Kathmandu" "IR Asia/Tehran" "JP Pacific/Kiritimati" "US Pacific/Honolulu"; do
  region=${place% *} zone=${place#* }
  [ $# -eq 0 ] || [[ " $* " == *" $region "* ]] || continue
  export TEST_RUNNER_TZ=$zone
  run_tests "$region in $zone" "$SIM" -testLanguage en -testRegion "$region" "${TESTS[@]}"
done
finish
