#!/usr/bin/env bash
# DEMO-mode behaviour test for the instinct-chat test build (com.instinct.chat.test).
mkdir -p seed
set -x
PKG=com.instinct.chat.test
APK=https://togo-rider-dl.pages.dev/apk/ichat/instinct-chat-test-0.1.69b.apk

curl -fL --retry 3 -o app.apk "$APK" || true
sha256sum app.apk | tee seed/apk.sha256 || true
ls -l app.apk | tee seed/apk.size || true
adb install -r app.apk > seed/install.txt 2>&1 || true
cat seed/install.txt || true
adb shell dumpsys package $PKG | grep -E 'versionName|versionCode' | head -3 | tee seed/version.txt || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put secure anr_show_background 0 || true
adb root || true
sleep 6
UID_APP=$(adb shell stat -c %u /data/data/$PKG 2>/dev/null | tr -d '\r')
echo "uid=$UID_APP" | tee seed/uid.txt || true


dismiss_anr() {
  for i in 1 2 3; do
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
    adb pull /sdcard/ui.xml /tmp/ui-anr.xml >/dev/null 2>&1
    if grep -q "isn't responding" /tmp/ui-anr.xml 2>/dev/null; then
      P=$(python3 - /tmp/ui-anr.xml "Wait" <<'PYW'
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
PYW
)
      echo "ANR dialog, tapping Wait -> $P" | tee -a seed/taps.log
      adb shell input tap $P || true
      sleep 2
    else
      return 0
    fi
  done
}

ensure_app() {
  P=$(adb shell pidof $PKG | tr -d '\r')
  if [ -z "$P" ]; then
    echo "app not running, relaunching" | tee -a seed/taps.log
    adb shell am start -W -n $PKG/com.instinct.chat.ListActivity > seed/relaunch-$1.txt 2>&1 || true
    sleep 6
  fi
}

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml "seed/ui-$1.xml" >/dev/null 2>&1; }

tap_text() {
  P=$(python3 - "seed/ui-$1.xml" "$2" <<'PYX'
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
PYX
)
  if [ -z "$P" ]; then echo "NOTFOUND:$2" | tee -a seed/taps.log; return 1; fi
  echo "tap $2 -> $P" | tee -a seed/taps.log
  adb shell input tap $P
}

tap_class() {
  P=$(python3 - "seed/ui-$1.xml" "$2" <<'PYX'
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
PYX
)
  if [ -z "$P" ]; then echo "NOTFOUND:$2" | tee -a seed/taps.log; return 1; fi
  echo "tap class $2 -> $P" | tee -a seed/taps.log
  adb shell input tap $P
}

# --- session: the test build is debuggable, so seed the token the login would set ---
adb shell am force-stop $PKG || true
adb shell mkdir -p /data/data/$PKG/shared_prefs || true
cat > /tmp/ic.xml <<'XML'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
<string name="token">__demo__</string>
</map>
XML
adb push /tmp/ic.xml /data/data/$PKG/shared_prefs/ic.xml || true
adb shell chown "$UID_APP:$UID_APP" /data/data/$PKG/shared_prefs/ic.xml || true
adb shell chmod 660 /data/data/$PKG/shared_prefs/ic.xml || true
adb shell restorecon -R /data/data/$PKG >/dev/null 2>&1 || true
adb shell ls -la /data/data/$PKG/shared_prefs | tee seed/prefs.txt || true

adb logcat -c || true
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell input keyevent 4 || true
sleep 3
adb shell am start -W -n $PKG/com.instinct.chat.ListActivity > seed/01-launch.txt 2>&1 || true
cat seed/01-launch.txt || true
sleep 7
dismiss_anr || true
ensure_app 01 || true
dump 01
adb exec-out screencap -p > seed/01-list.png || true
adb shell pidof $PKG | tee seed/pid-01.txt || true

tap_text 01 "تجربة" || true
sleep 6
dismiss_anr || true
ensure_app 02 || true
dump 02
adb exec-out screencap -p > seed/02-chat-open.png || true
adb shell pidof $PKG | tee seed/pid-02.txt || true

# item 1: standing at the bottom while demo messages keep arriving
sleep 14
dismiss_anr || true
ensure_app 03 || true
dump 03
adb exec-out screencap -p > seed/03-bottom-arrivals.png || true
adb shell pidof $PKG | tee seed/pid-03.txt || true

# item 3/2: scroll up more than a screen (drag DOWN = older), then leave it untouched
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 2
dismiss_anr || true
ensure_app 04 || true
dump 04
adb exec-out screencap -p > seed/04-upscroll.png || true
sleep 12
dismiss_anr || true
ensure_app 05 || true
dump 05
adb exec-out screencap -p > seed/05-up-12s.png || true
sleep 12
dismiss_anr || true
ensure_app 06 || true
dump 06
adb exec-out screencap -p > seed/06-up-24s.png || true
adb shell pidof $PKG | tee seed/pid-06.txt || true
if cmp -s seed/05-up-12s.png seed/06-up-24s.png; then echo IDLE-IDENTICAL > seed/idle-compare.txt; else echo IDLE-DIFFERENT > seed/idle-compare.txt; fi

# jump-down pill
tap_text 06 "جديدة" || tap_text 06 "جديد" || true
sleep 3
dismiss_anr || true
ensure_app 07 || true
dump 07
adb exec-out screencap -p > seed/07-after-jump.png || true

# item 6: close and reopen twice
adb shell input keyevent 4 || true
sleep 3
dismiss_anr || true
ensure_app 08 || true
dump 08
adb exec-out screencap -p > seed/08-list-back.png || true
tap_text 08 "تجربة" || true
sleep 6
dismiss_anr || true
ensure_app 09 || true
dump 09
adb exec-out screencap -p > seed/09-reopen.png || true
adb shell pidof $PKG | tee seed/pid-09.txt || true
adb shell input keyevent 4 || true
sleep 3
tap_text 08 "تجربة" || true
sleep 6
dismiss_anr || true
ensure_app 10 || true
dump 10
adb exec-out screencap -p > seed/10-reopen2.png || true
adb shell pidof $PKG | tee seed/pid-10.txt || true

adb logcat -d > seed/logcat.txt || true
grep -c 'FATAL EXCEPTION' seed/logcat.txt | tee seed/fatal-count.txt || true
grep -A20 'FATAL EXCEPTION' seed/logcat.txt > seed/crash.txt 2>/dev/null || true
grep -iE 'hideJumpDown|newMsgCount|jumpDown|NullPointer' seed/logcat.txt | tail -30 > seed/jump-lines.txt 2>/dev/null || true
sha256sum seed/*.png | tee seed/png-hashes.txt || true
echo DONE | tee seed/DONE.txt
