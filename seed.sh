#!/usr/bin/env bash
# Seed a local conversation into instinct-chat and drive the chat screen.
mkdir -p seed
set -x

APK=https://togo-rider-dl.pages.dev/apk/ichat/instinct-chat-0.1.68-fix.apk
curl -fL --retry 3 -o app.apk "$APK" || true
sha256sum app.apk | tee seed/apk.sha256 || true

adb install -r app.apk > seed/install.txt 2>&1 || true
cat seed/install.txt || true
adb shell pm grant com.instinct.chat android.permission.POST_NOTIFICATIONS || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put secure anr_show_background 0 || true
adb shell pm path com.instinct.chat | tee seed/pm-path.txt || true

adb root || true
sleep 8
adb shell id | tee seed/adb-id.txt || true
adb shell ls -la /data/data/com.instinct.chat | tee seed/datadir.txt || true

UID_APP=$(adb shell stat -c %u /data/data/com.instinct.chat 2>/dev/null | tr -d '\r')
echo "uid=$UID_APP" | tee seed/uid.txt || true

cat > /tmp/msgs_1.json <<'JSON'
[{"id":"101","sender":"sara","sender_label":"سارة","body":"أهلاً يا طارق، الطلب وصل ولا لسه؟","kind":"text","created_at":"2026-12-30T00:10:00Z"},
{"id":"102","sender":"tarek","body":"وصل خلاص، جاي في الطريق","kind":"text","created_at":"2026-12-30T00:11:00Z"},
{"id":"103","sender":"sara","body":"تمام، استنى عليا عند البوابة","kind":"text","created_at":"2026-12-30T00:12:00Z"},
{"id":"104","sender":"sara","body":"","kind":"voice","duration_sec":7,"created_at":"2026-12-30T00:13:00Z"},
{"id":"105","sender":"tarek","body":"سمعت الرسالة، هبدأ أتحرك","kind":"text","quote_id":"104","quote_body":"","quote_kind":"voice","quote_sender":"sara","created_at":"2026-12-30T00:14:00Z"},
{"id":"106","sender":"sara","body":"","kind":"image","created_at":"2026-12-30T00:15:00Z"},
{"id":"107","sender":"tarek","body":"وصلت البوابة","kind":"text","created_at":"2026-12-30T00:16:00Z"},
{"id":"108","sender":"sara","body":"رسالة 8 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:17:00Z"},
{"id":"109","sender":"tarek","body":"رسالة 9 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:18:00Z"},
{"id":"110","sender":"sara","body":"رسالة 10 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:19:00Z"},
{"id":"111","sender":"tarek","body":"رسالة 11 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:20:00Z"},
{"id":"112","sender":"sara","body":"رسالة 12 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:21:00Z"},
{"id":"113","sender":"tarek","body":"رسالة 13 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:22:00Z"},
{"id":"114","sender":"sara","body":"رسالة 14 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:23:00Z"},
{"id":"115","sender":"tarek","body":"رسالة 15 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:24:00Z"},
{"id":"116","sender":"sara","body":"رسالة 16 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:25:00Z"},
{"id":"117","sender":"tarek","body":"رسالة 17 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:26:00Z"},
{"id":"118","sender":"sara","body":"رسالة 18 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:27:00Z"},
{"id":"119","sender":"tarek","body":"رسالة 19 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:28:00Z"},
{"id":"120","sender":"sara","body":"رسالة 20 في المحادثة التجريبية","kind":"text","created_at":"2026-12-30T00:29:00Z"}]
JSON

cat > /tmp/ic.xml <<'XML'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
<string name="token">seed-token-local</string>
<string name="conv_cache">[{"id":1,"title":"سارة","last_body":"وصلت البوابة","last_at":"2026-12-30T00:16:00Z","unread":3}]</string>
<string name="last_conv">1</string>
</map>
XML

cp /tmp/msgs_1.json seed/msgs_1.json || true
cp /tmp/ic.xml seed/ic.xml || true
wc -c /tmp/msgs_1.json /tmp/ic.xml | tee seed/sizes.txt || true

adb shell mkdir -p /data/data/com.instinct.chat/shared_prefs /data/data/com.instinct.chat/cache || true
adb push /tmp/ic.xml /data/data/com.instinct.chat/shared_prefs/ic.xml | tee seed/push1.txt || true
adb push /tmp/msgs_1.json /data/data/com.instinct.chat/cache/msgs_1.json | tee seed/push2.txt || true
adb shell chown "$UID_APP:$UID_APP" /data/data/com.instinct.chat/shared_prefs/ic.xml /data/data/com.instinct.chat/cache/msgs_1.json | tee seed/chown.txt || true
adb shell chmod 660 /data/data/com.instinct.chat/shared_prefs/ic.xml /data/data/com.instinct.chat/cache/msgs_1.json || true
adb shell restorecon -R /data/data/com.instinct.chat >/dev/null 2>&1 || true
adb shell ls -la /data/data/com.instinct.chat/shared_prefs /data/data/com.instinct.chat/cache | tee seed/seeded.txt || true
adb shell "head -c 200 /data/data/com.instinct.chat/cache/msgs_1.json" | tee seed/msgs-head.txt || true

adb logcat -c || true
adb shell cmd connectivity airplane-mode enable > seed/airplane.txt 2>&1 || true
adb shell svc wifi disable >> seed/airplane.txt 2>&1 || true
adb shell svc data disable >> seed/airplane.txt 2>&1 || true
sleep 3

adb shell am force-stop com.instinct.chat || true
adb shell input keyevent 4 || true
adb shell am start -W -n com.instinct.chat/.ListActivity > seed/launch-list.txt 2>&1 || true
cat seed/launch-list.txt || true
sleep 8
adb exec-out screencap -p > seed/1-list.png || true
adb shell pidof com.instinct.chat | tee seed/pid-list.txt || true
adb shell dumpsys window | grep -m2 mCurrentFocus | tee seed/focus-list.txt || true

adb shell am start -W -n com.instinct.chat/.ChatActivity --el conv 1 > seed/launch-chat.txt 2>&1 || true
cat seed/launch-chat.txt || true
sleep 6
adb exec-out screencap -p > seed/2-chat.png || true
adb shell pidof com.instinct.chat | tee seed/pid-chat-open.txt || true
adb shell dumpsys window | grep -m2 mCurrentFocus | tee seed/focus-chat.txt || true

adb shell input keyevent 4 || true
adb shell input swipe 540 1400 540 400 300 || true
sleep 1
adb shell input keyevent 4 || true
adb shell input swipe 540 1400 540 400 300 || true
sleep 1
adb shell input swipe 540 500 540 1500 300 || true
sleep 2
adb exec-out screencap -p > seed/3-after-scroll.png || true
adb shell pidof com.instinct.chat | tee seed/pid-after-scroll.txt || true
adb shell input tap 540 1200 || true
sleep 2
adb exec-out screencap -p > seed/4-after-tap.png || true
adb shell pidof com.instinct.chat | tee seed/pid-after-tap.txt || true

adb logcat -d > seed/logcat.txt || true
grep -c 'FATAL EXCEPTION' seed/logcat.txt | tee seed/fatal-count.txt || true
grep -A20 'FATAL EXCEPTION' seed/logcat.txt > seed/crash.txt 2>/dev/null || true
grep -i 'hideJumpDown\|instinct.chat' seed/logcat.txt | tail -40 > seed/app-lines.txt 2>/dev/null || true

adb shell am force-stop com.instinct.chat || true
adb shell am start -W -n com.instinct.chat/.ListActivity > seed/relaunch.txt 2>&1 || true
sleep 6
adb exec-out screencap -p > seed/5-relaunch.png || true
adb shell pidof com.instinct.chat | tee seed/pid-relaunch.txt || true

adb shell cmd connectivity airplane-mode disable >/dev/null 2>&1 || true
echo DONE | tee seed/DONE.txt
