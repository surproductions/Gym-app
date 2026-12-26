#!/bin/bash
# Xcode's checks for mistakes that only sometimes show: two threads in the same memory at once ("threads"), and memory used
# after it was given back ("memory"). The app is many times slower with them, so the tests get more time.
. Tools/probe/lib.sh
[ $# -gt 0 ] || set -- threads memory
export TEST_RUNNER_PATIENCE=15
TESTS=()
for t in AllScreensTests FigureTests/testEveryAnimationIsDrawn FigureTests/testColorsDoNotFlash FriendsTests ClaudeTests MealPhotoTests \
         BackupChoicesTests DamagedDataTests; do
  TESTS+=("-only-testing:GymLogTests/$t")
done
for what in "$@"; do
  case $what in
    threads) OPTION=-enableThreadSanitizer ;;
    memory) OPTION=-enableAddressSanitizer ;;
    *) echo "No check called $what"; FAILED=$((FAILED + 1)); continue ;;
  esac
  build_tests $OPTION YES
  SIM=$(make_sim "Sanitize $what")
  start_sim "$SIM"
  LIMIT=2800 PER_TEST=1200 MOST_PER_TEST=1200 run_tests "$what" "$SIM" $OPTION YES "${TESTS[@]}"
done
finish
