#!/usr/bin/env bash
# Six-item behaviour test against the local mock backend (test build only).
mkdir -p seed
set -x
PKG=com.instinct.chat.test
APK=https://togo-rider-dl.pages.dev/apk/ichat/instinct-chat-test-0.1.70.apk
WANT_SHA=b4dfdfc5775e50c57d500ee2b45fd04652b57dae93ff458dbecf54379d829f22
BASE=http://10.0.2.2:8787

curl -fL --retry 3 -o app.apk "$APK" || true
for try in 1 2 3; do
  curl -fL --retry 3 -o app.apk "$APK?cb=$(date +%s%N)" || true
  GOT=$(sha256sum app.apk | awk '{print $1}')
  echo "try=$try sha=$GOT" | tee -a seed/apk.sha256
  [ "$GOT" = "$WANT_SHA" ] && break
  sleep 5
done
if [ "$GOT" != "$WANT_SHA" ]; then echo "APK SHA MISMATCH" > seed/APK-BAD.txt; fi
adb install -r app.apk > seed/install.txt 2>&1 || true
cat seed/install.txt || true
adb shell dumpsys package $PKG | grep -E 'versionName|versionCode' | head -3 | tee seed/version.txt || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb shell settings put global hide_error_dialogs 1 || true
adb root || true
sleep 6
UID_APP=$(adb shell stat -c %u /data/data/$PKG 2>/dev/null | tr -d '\r')
echo "uid=$UID_APP" | tee seed/uid.txt || true

# session + server base, written through run-as (the build is debuggable; no adb root)
adb shell am force-stop $PKG || true
cat > /tmp/ic.xml <<'XML'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
<string name="token">seed-token-local</string>
</map>
XML
cat > /tmp/ic_test.xml <<'XML'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
<string name="base">http://10.0.2.2:8787</string>
</map>
XML
adb push /tmp/ic.xml /data/local/tmp/ic.xml || true
adb push /tmp/ic_test.xml /data/local/tmp/ic_test.xml || true
adb shell mkdir -p /data/data/$PKG/shared_prefs || true
adb shell "cat /data/local/tmp/ic.xml > /data/data/$PKG/shared_prefs/ic.xml" || true
adb shell "cat /data/local/tmp/ic_test.xml > /data/data/$PKG/shared_prefs/ic_test.xml" || true
adb shell chown "$UID_APP:$UID_APP" /data/data/$PKG/shared_prefs/ic.xml /data/data/$PKG/shared_prefs/ic_test.xml || true
adb shell chmod 660 /data/data/$PKG/shared_prefs/ic.xml /data/data/$PKG/shared_prefs/ic_test.xml || true
adb shell restorecon -R /data/data/$PKG >/dev/null 2>&1 || true
adb shell ls -la /data/data/$PKG/shared_prefs | tee seed/prefs.txt || true
echo "prefs done" > seed/step-prefs.txt

# local mock backend on the runner host, reachable from the emulator at 10.0.2.2
rm -f seed/server.log
SCENARIO=scenario.json LOG=seed/server.log PORT=8787 nohup python3 mock_server.py > seed/server.out 2>&1 &
SRV=$!
sleep 2
curl -sS -m 5 "http://127.0.0.1:8787/api/login" | tee seed/server-ping.txt || true
adb shell "curl -sS -m 5 http://10.0.2.2:8787/api/login 2>/dev/null || echo NO_CURL_ON_DEVICE" | tee seed/device-ping.txt || true

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml "seed/ui-$1.xml" >/dev/null 2>&1; }

dismiss_anr() {
  for i in 1 2 3; do
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
    adb pull /sdcard/ui.xml /tmp/ui-anr.xml >/dev/null 2>&1
    if grep -q "isn't responding" /tmp/ui-anr.xml 2>/dev/null; then
      P=$(python3 - /tmp/ui-anr.xml "Wait" <<'PYW'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and 'Wait' in t.group(1):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYW
)
      echo "ANR dialog -> tap Wait $P" | tee -a seed/taps.log
      adb shell input tap $P || true
      sleep 2
    else
      return 0
    fi
  done
}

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

adb logcat -c || true
adb shell am force-stop com.google.android.apps.nexuslauncher || true
adb shell input keyevent 4 || true
sleep 2
adb shell am start -W -n $PKG/com.instinct.chat.ListActivity > seed/01-launch.txt 2>&1 || true
cat seed/01-launch.txt || true
sleep 8
dismiss_anr || true
dump 01
adb exec-out screencap -p > seed/01-list.png || true
adb shell pidof $PKG | tee seed/pid-01.txt || true

tap_text 01 "سارة" || true
sleep 6
dismiss_anr || true
dump 02
adb exec-out screencap -p > seed/02-chat-bottom.png || true
adb shell pidof $PKG | tee seed/pid-02.txt || true

# item 3/2: scroll up before the first arrival (arrival at t+70s)
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 2
dismiss_anr || true
dump 03
adb exec-out screencap -p > seed/03-scrolled-up.png || true
adb shell pidof $PKG | tee seed/pid-03.txt || true

# wait for the text arrival (t+70s) and see what the screen does
sleep 12
dismiss_anr || true
dump 04
adb exec-out screencap -p > seed/04-after-text-arrival.png || true
sleep 8
dismiss_anr || true
dump 05
adb exec-out screencap -p > seed/05-later.png || true
adb shell pidof $PKG | tee seed/pid-05.txt || true
sleep 8
dismiss_anr || true
dump 05b
adb exec-out screencap -p > seed/05b-later2.png || true

# item 4/3: tap the jump-down pill if it exists (search the exact counter wording)
tap_text 05 "رسايل جديدة" || tap_text 05 "جديدة (" || adb shell input tap 151 2066 || true
sleep 4
dismiss_anr || true
dump 06
adb exec-out screencap -p > seed/06-after-jump.png || true

# item 5: scroll up again and wait for the image arrival (t+130s)
adb shell input swipe 360 400 360 1450 600 || true
sleep 1
adb shell input swipe 360 400 360 1450 600 || true
sleep 20
dismiss_anr || true
dump 07
adb exec-out screencap -p > seed/07-before-image.png || true
sleep 20
dismiss_anr || true
dump 08
adb exec-out screencap -p > seed/08-after-image.png || true
adb shell pidof $PKG | tee seed/pid-08.txt || true

# item 6: close and reopen twice
adb shell input keyevent 4 || true
sleep 3
dismiss_anr || true
dump 09
adb exec-out screencap -p > seed/09-list.png || true
tap_text 09 "سارة" || true
sleep 6
dismiss_anr || true
dump 10
adb exec-out screencap -p > seed/10-reopen.png || true
adb shell pidof $PKG | tee seed/pid-10.txt || true
adb shell input keyevent 4 || true
sleep 3
tap_text 09 "سارة" || true
sleep 6
dismiss_anr || true
dump 11
adb exec-out screencap -p > seed/11-reopen2.png || true
adb shell pidof $PKG | tee seed/pid-11.txt || true

adb logcat -d > seed/logcat.txt || true
grep -c 'FATAL EXCEPTION' seed/logcat.txt | tee seed/fatal-count.txt || true
grep -A20 'FATAL EXCEPTION' seed/logcat.txt > seed/crash.txt 2>/dev/null || true
kill $SRV 2>/dev/null || true
sha256sum seed/*.png | tee seed/png-hashes.txt || true
echo DONE | tee seed/DONE.txt
