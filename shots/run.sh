#!/usr/bin/env bash
cd "$GITHUB_WORKSPACE"
PKG=$(cat shots/pkg.txt); ACT=$(cat shots/activity.txt); EXTRAS=$(cat shots/extras.txt)
set -x
adb logcat -c || true
adb install -r base.apk > shots/install-base.txt 2>&1 || true
cat shots/install-base.txt || true
adb shell am start -W -n "$PKG/$ACT" $EXTRAS > shots/launch-base.txt 2>&1 || true
cat shots/launch-base.txt || true
sleep 10
adb exec-out screencap -p > shots/1-base-10s.png || true
adb logcat -d > shots/base-logcat.txt || true
if [ -f new.apk ]; then
  adb logcat -c || true
  adb install -r new.apk > shots/install-new.txt 2>&1 || true
  cat shots/install-new.txt || true
  adb shell dumpsys package "$PKG" > shots/pkg-new.txt 2>&1 || true
  adb shell am start -W -n "$PKG/$ACT" $EXTRAS > shots/launch-new.txt 2>&1 || true
  cat shots/launch-new.txt || true
  sleep 10
  adb exec-out screencap -p > shots/2-new-10s.png || true
  adb shell pidof "$PKG" > shots/pid-after-open.txt 2>&1 || true
  adb shell input tap 540 500 || true
  sleep 10
  adb exec-out screencap -p > shots/3-new-after-tap.png || true
  adb shell pidof "$PKG" > shots/pid-after-tap.txt 2>&1 || true
  adb shell input swipe 540 1600 540 600 300 || true; sleep 2
  adb exec-out screencap -p > shots/4-new-scroll1.png || true
  adb shell input swipe 540 600 540 1600 300 || true; sleep 2
  adb shell input swipe 540 1600 540 600 300 || true; sleep 2
  adb shell input swipe 540 600 540 1600 300 || true; sleep 2
  adb exec-out screencap -p > shots/5-new-scroll2.png || true
  adb shell pidof "$PKG" > shots/pid-after-scroll.txt 2>&1 || true
  adb shell dumpsys window > shots/new-window.txt 2>&1 || true
  adb logcat -d > shots/new-logcat.txt || true
  grep -nE "FATAL EXCEPTION|AndroidRuntime|ANR in|beginning of crash|hideJumpDown" shots/new-logcat.txt > shots/new-crash-lines.txt || true
  tail -200 shots/new-logcat.txt > shots/new-logcat-tail200.txt || true
  adb shell am force-stop "$PKG" || true; sleep 2
  adb logcat -c || true
  adb shell am start -W -n "$PKG/$ACT" $EXTRAS > shots/launch-relaunch.txt 2>&1 || true
  sleep 8
  adb exec-out screencap -p > shots/6-relaunch.png || true
  adb shell pidof "$PKG" > shots/pid-after-relaunch.txt 2>&1 || true
  adb logcat -d > shots/relaunch-logcat.txt || true
fi
adb logcat -d > shots/logcat-all.txt || true
echo DONE
