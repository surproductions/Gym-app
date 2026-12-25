#!/bin/bash
# Only checks that the app and all its tests compile: a few minutes, instead of finding out after the queue for a longer check.
. Tools/probe/lib.sh
build_tests
grep -aE "warning:" "$LOGS/build.log" | grep -v "Metadata extraction\|appintents" | sed "s#$PWD/##" | sort -u | head -60
echo "PROBE it all compiles"
finish
