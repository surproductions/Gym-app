#!/bin/bash
# Stops the app at different moments after a set is logged: the set must still be there. Then the same without the line that
# saves right away, to show what it's for.
. Tools/probe/lib.sh
SIM=$(make_sim "Stopped")
start_sim "$SIM"
try() {
  build_tests
  for after in 0 0.3 1 3; do
    export TEST_RUNNER_STOP_AFTER=$after
    run_tests "$1, stopped after $after s" "$SIM" -only-testing:GymLogUITests/StoppedAppUITests
  done
}
try "saving right away"
KEPT=$FAILED
sed -i '' '/\.task(id: dataSignature)/,/Task\.sleep/ { /context\.save()/d; }' GymLogApp.swift
git diff --stat GymLogApp.swift
rm -f build/.probe
try "leaving it to iOS"
git checkout -q GymLogApp.swift
rm -f build/.probe
FAILED=$KEPT
finish
