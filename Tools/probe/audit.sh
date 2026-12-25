#!/bin/bash
# Apple's accessibility audit of the main screens.
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Audit")
start_sim "$SIM"
export TEST_RUNNER_AUDIT=1
run_tests "audit" "$SIM" -only-testing:GymLogUITests/AccessibilityUITests
finish
