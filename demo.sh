#!/usr/bin/env bash
# DEMO-mode behaviour test for the instinct-chat test build.
mkdir -p seed
set -x
PKG=com.instinct.chat.test
APK=https://togo-rider-dl.pages.dev/apk/ichat/instinct-chat-test-0.1.69.apk

curl -fL --retry 3 -o app.apk "$APK" || true
sha256sum app.apk | tee seed/apk.sha256 || true
ls -l app.apk | tee seed/apk.size || true
adb install -r app.apk > seed/install.txt 2>&1 || true
cat seed/install.txt || true
adb shell dumpsys package $PKG | grep -E 'versionName|versionCode' | head -3 | tee seed/version.txt || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put secure anr_show_background 0 || true

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml "seed/ui-$1.xml" >/dev/null 2>&1; }

tap_text() {
  P=$(python3 - "seed/ui-$1.xml" "$2" <<'PY'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
want = sys.argv[2]
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and want in t.group(1):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
)
  if [ -z "$P" ]; then echo "NOTFOUND:$2" | tee -a seed/taps.log; return 1; fi
  echo "tap $2 -> $P" | tee -a seed/taps.log
  adb shell input tap $P
}

tap_class() {
  P=$(python3 - "seed/ui-$1.xml" "$2" <<'PY'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
want = sys.argv[2]
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    c = re.search(r'class="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if c and b and want in c.group(1):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
)
  if [ -z "$P" ]; then echo "NOTFOUND:$2" | tee -a seed/taps.log; return 1; fi
  echo "tap class $2 -> $P" | tee -a seed/taps.log
  adb shell input tap $P
}

adb logcat -c || true
adb shell am force-stop $PKG || true
adb shell input keyevent 4 || true
adb shell am start -W -n $PKG/com.instinct.chat.LoginActivity > seed/01-launch.txt 2>&1 || true
cat seed/01-launch.txt || true
sleep 6
dump 01
adb exec-out screencap -p > seed/01-login.png || true

tap_class 01 "EditText" || true
sleep 1
adb shell input text "01000000000" || true
sleep 1
adb shell input keyevent 4 || true
sleep 1
dump 02
adb exec-out screencap -p > seed/02-typed.png || true
tap_text 02 "دخول" || true
sleep 5
dump 03
if grep -q "سجّل دخولك" seed/ui-03.xml 2>/dev/null; then
  adb shell input keyevent 4 || true
  sleep 1
  tap_text 03 "دخول" || true
  sleep 5
  dump 03b
  adb exec-out screencap -p > seed/03b-retry.png || true
fi
adb exec-out screencap -p > seed/03-list.png || true
adb shell pidof $PKG | tee seed/pid-03.txt || true

LAST=03; grep -q "سجّل دخولك" seed/ui-03b.xml 2>/dev/null && LAST=03b
tap_text $LAST "تجربة" || true
sleep 6
dump 04
adb exec-out screencap -p > seed/04-chat-open.png || true
adb shell pidof $PKG | tee seed/pid-04.txt || true

# item 1: standing at the bottom while messages arrive
sleep 14
dump 05
adb exec-out screencap -p > seed/05-bottom-after-arrivals.png || true
adb shell pidof $PKG | tee seed/pid-05.txt || true

# item 3/2: scroll up more than a screen (drag DOWN moves the view to older messages), then leave it untouched
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 2
dump 06
adb exec-out screencap -p > seed/06-upscroll.png || true
sleep 10
dump 07
adb exec-out screencap -p > seed/07-up-10s.png || true
sleep 12
dump 08
adb exec-out screencap -p > seed/08-up-22s.png || true
adb shell pidof $PKG | tee seed/pid-08.txt || true

# tap the jump-down pill if it is there
tap_text 08 "جديدة" || tap_text 08 "جديد" || true
sleep 3
dump 09
adb exec-out screencap -p > seed/09-after-jump.png || true

# item 6: close and reopen the conversation twice
adb shell input keyevent 4 || true
sleep 3
dump 10
adb exec-out screencap -p > seed/10-list-back.png || true
tap_text 10 "تجربة" || true
sleep 5
dump 11
adb exec-out screencap -p > seed/11-reopen.png || true
adb shell pidof $PKG | tee seed/pid-11.txt || true
adb shell input keyevent 4 || true
sleep 2
tap_text 11 "تجربة" || tap_class 11 "android.widget.ListView" || true
sleep 5
dump 12
adb exec-out screencap -p > seed/12-reopen2.png || true
adb shell pidof $PKG | tee seed/pid-12.txt || true

if cmp -s seed/D-idle45.png seed/E-idle60.png; then echo "IDLE-IDENTICAL" > seed/idle-compare.txt; else echo "IDLE-DIFFERENT" > seed/idle-compare.txt; fi
adb logcat -d > seed/logcat.txt || true
grep -c 'FATAL EXCEPTION' seed/logcat.txt | tee seed/fatal-count.txt || true
grep -A20 'FATAL EXCEPTION' seed/logcat.txt > seed/crash.txt 2>/dev/null || true
grep -iE 'hideJumpDown|newMsgCount|jumpDown|NullPointer' seed/logcat.txt | tail -30 > seed/jump-lines.txt 2>/dev/null || true
sha256sum seed/*.png | tee seed/png-hashes.txt || true
echo DONE | tee seed/DONE.txt
