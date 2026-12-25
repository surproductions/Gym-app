#!/bin/bash
# The parts of iOS around the app, one simulator each: "around" for all of them, or "around:widgets+calendar" for some.
# reminders, calendar, calendarAsk, notificationsAsk, health, widgets, lockscreen, files
. Tools/probe/lib.sh
# Signed (with nobody's name), because the shared data of the widgets and Apple Health need the app's entitlements.
build_tests CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
[ $# -gt 0 ] || set -- reminders calendar calendarAsk notificationsAsk health widgets lockscreen files
page=0
one() {   # one CHECK TEST
  page=$((page + 20))
  TEST_RUNNER_CHECK=$1 TEST_RUNNER_GALLERY_FROM=$page run_tests "$1" "$SIM" -only-testing:"$2"
}
APP=build/Build/Products/Debug-iphonesimulator/GymLog.app
for check in "$@"; do
  SIM=$(make_sim "$check")
  start_sim "$SIM"
  case $check in
    reminders) one reminders GymLogTests/AroundTheAppTests/testEveryReminderAtOnce ;;
    calendar)
      xcrun simctl install "$SIM" "$APP"
      xcrun simctl privacy "$SIM" grant calendar com.surproductions.gymlog
      one calendar GymLogTests/AroundTheAppTests/testGymDaysOnTheCalendar ;;
    calendarAsk) one calendarAsk GymLogUITests/AroundTheAppUITests/testCalendarQuestion ;;
    notificationsAsk) one notificationsAsk GymLogUITests/AroundTheAppUITests/testNotificationsQuestion ;;
    health)
      one health GymLogUITests/AroundTheAppUITests/testAllowingHealth
      one health GymLogTests/AroundTheAppTests/testAppleHealth ;;
    widgets) one widgets GymLogUITests/AroundTheAppUITests/testWidgets ;;
    lockscreen) one lockscreen GymLogUITests/AroundTheAppUITests/testLockScreen ;;
    files)
      one files GymLogUITests/AroundTheAppUITests/testBackupThroughFiles
      # The copy iOS made of the opened file mustn't stay behind.
      echo "PROBE left in the Inbox: $(ls "$(xcrun simctl get_app_container "$SIM" com.surproductions.gymlog data)/Documents/Inbox" 2>/dev/null | tr '\n' ' ')" ;;
    *) echo "No check called $check"; FAILED=$((FAILED + 1)) ;;
  esac
  xcrun simctl shutdown "$SIM"
done
finish
