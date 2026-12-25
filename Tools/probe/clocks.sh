#!/bin/bash
# The app's own tests on days that go wrong: the clocks change, midnight passes, the year ends, February 29, and the first
# and last day of the week. They all use today's date, so the Mac's clock (which the simulator follows) is moved there.
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Clock")
start_sim "$SIM"
TESTS=()
for t in EdgeCaseTests BackupCompatibilityTests CalorieBalanceTests CardClockTests ClockTests FinishFlowTests \
         LoadKindTests NextExerciseTests OnboardingTests PhaseOneTests SessionStaleTests WorkoutNudgeTests AllScreensTests/testTabsOpen; do
  TESTS+=("-only-testing:GymLogTests/$t")
done
NO_COMPLAINTS=1
sudo systemsetup -setusingnetworktime off >/dev/null 2>&1
# The real time, from the clock that only counts up.
REAL=$(python3 -c 'import time; print(time.time() - time.monotonic())')
back() { sudo date -u "$(python3 -c "import time; print(time.strftime('%m%d%H%M%Y.%S', time.gmtime($REAL + time.monotonic())))")" >/dev/null; }
trap back EXIT
# at UTC-TIME ZONE WHAT
at() {
  export TEST_RUNNER_TZ=$2
  sudo date -u "$1" >/dev/null
  run_tests "$3" "$SIM" "${TESTS[@]}"
  back
}
at 031417002027.00 America/New_York "clocks went forward this morning"
at 031405302027.00 America/New_York "clocks go forward in an hour and a half"
at 110705302027.00 America/New_York "the hour that comes twice"
at 110723002027.00 America/New_York "clocks went back this morning"
at 043008002027.00 Africa/Cairo "a day without a midnight"
at 022917002028.00 America/New_York "February 29"
at 010104582027.50 America/New_York "New Year's Eve, a minute to midnight"
at 010314002027.00 America/New_York "a Sunday morning"
at 010923002027.00 America/New_York "a Saturday evening"
finish
