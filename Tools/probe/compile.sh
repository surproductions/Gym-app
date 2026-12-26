#!/bin/bash
# Only checks that the app and all its tests compile, the Watch app's too: a few minutes, instead of finding out after the
# queue for a longer check.
. Tools/probe/lib.sh
# Every mistake at once, not only the first file's.
ALL=(-IDEBuildingContinueBuildingAfterErrors=YES 'OTHER_SWIFT_FLAGS=$(inherited) -continue-building-after-errors')
BAD=0
for WHAT in "GymLog iOS" "GymLogWatch watchOS"; do
  read -r SCHEME PLATFORM <<< "$WHAT"
  xcodebuild -project GymLog.xcodeproj -scheme "$SCHEME" -destination "generic/platform=$PLATFORM Simulator" ARCHS=arm64 \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO "${ALL[@]}" build-for-testing > "$LOGS/$SCHEME.log" 2>&1 \
    || { BAD=1; echo "---- $SCHEME doesn't build"; tail -30 "$LOGS/$SCHEME.log"; }
  grep -aE "error:|warning:" "$LOGS/$SCHEME.log" | grep -v "Metadata extraction\|appintents" | sed "s#$PWD/##" | sort -u | head -80
done
[ $BAD -eq 0 ] && echo "PROBE it all compiles"
exit $BAD
