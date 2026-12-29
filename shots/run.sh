#!/usr/bin/env bash
cd "$GITHUB_WORKSPACE"
PKG=$(cat shots/pkg.txt)
ACT=$(cat shots/activity.txt)
set -x
adb logcat -c
adb install -r base.apk > shots/install-base.txt 2>&1; echo "install-base rc=$?"
cat shots/install-base.txt
adb shell dumpsys package "$PKG" > shots/pkg-base.txt
adb shell pm grant "$PKG" android.permission.ACCESS_FINE_LOCATION
adb shell pm grant "$PKG" android.permission.ACCESS_COARSE_LOCATION
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS
adb shell am start -W -n "$PKG/$ACT" > shots/launch-base.txt 2>&1
sleep 5
adb exec-out screencap -p > shots/1-base-5s.png
sleep 15
adb exec-out screencap -p > shots/2-base-20s.png
adb logcat -d > shots/base-logcat.txt
if [ -f new.apk ]; then
  adb logcat -c
  adb install -r new.apk > shots/install-new.txt 2>&1; echo "install-new rc=$?"
  cat shots/install-new.txt
  adb shell dumpsys package "$PKG" > shots/pkg-new.txt
  adb shell am start -W -n "$PKG/$ACT" > shots/launch-new.txt 2>&1
  sleep 5
  adb exec-out screencap -p > shots/3-new-5s.png
  sleep 15
  adb exec-out screencap -p > shots/4-new-20s.png
  adb shell dumpsys window > shots/new-window.txt
  adb logcat -d > shots/new-logcat.txt
  adb shell pidof "$PKG" > shots/new-pid.txt 2>&1
  grep -nE "FATAL EXCEPTION|AndroidRuntime|ANR in|beginning of crash" shots/new-logcat.txt > shots/new-crash-lines.txt
fi
adb logcat -d > shots/logcat-all.txt
