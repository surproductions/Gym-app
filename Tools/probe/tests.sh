#!/bin/bash
# Runs just the tests named, once. In the workflow: "tests:GymLogTests/ClockTests+GymLogUITests".
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Tests")
start_sim "$SIM"
ONLY=()
for t in "$@"; do ONLY+=("-only-testing:$t"); done
run_tests "tests" "$SIM" "${ONLY[@]}"
finish
