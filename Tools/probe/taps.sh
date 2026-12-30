#!/bin/bash
# Taps around in the app at random. "taps" for eight goes, or "taps:SEED+SEED" to repeat some.
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Taps")
start_sim "$SIM"
export TEST_RUNNER_TAPS=${TAPS:-120}
[ $# -gt 0 ] || set -- 1 2 3 4 5 6 7 8
for seed in "$@"; do
  export TEST_RUNNER_TAPS_SEED=$seed
  WATCH_APP=1 PER_TEST=1200 MOST_PER_TEST=1200 LIMIT=1500 run_tests "taps $seed" "$SIM" -only-testing:GymLogUITests/RandomTapsUITests
done
finish
