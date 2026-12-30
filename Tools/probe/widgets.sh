#!/bin/bash
# Pictures of every widget and the Lock Screen's workout, in every state, on small and large iPhones with small and big text.
. Tools/probe/lib.sh
build_tests
SIM=$(make_sim "Widgets")
TEST_RUNNER_GALLERY_FROM=0 run_tests "widgets" "$SIM" -only-testing:GymLogWidgetTests
finish
