#!/usr/bin/env bash
# RIDER (target from watch.json) — login (secrets), GPS, map, station circles at 3 zooms, capsule/card/notifications.
# Credentials come from workflow env (GitHub Actions secrets). They are never echoed.
mkdir -p seed
PKG=dev.togo.rider.offlinemap
# The target build comes from seed/target-in.txt (written by mock.sh from urls.txt):
# line 1 = APK URL, then optional sha=/size= lines. No dependency on the togo-rider-dl route.
TIN=seed/target-in.txt
APK=$(sed -n '1p' "$TIN")
WANT_SHA=$(sed -n 's/^sha=//p' "$TIN" | head -1); [ -z "$WANT_SHA" ] && WANT_SHA=none
WANT_SIZE=$(sed -n 's/^size=//p' "$TIN" | head -1); [ -z "$WANT_SIZE" ] && WANT_SIZE=0
echo "target: $APK" | tee seed/target.txt
echo "want: sha=$WANT_SHA size=$WANT_SIZE" | tee -a seed/target.txt
set -x

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml "seed/ui-$1.xml" >/dev/null 2>&1; }
tapxy() { echo "tap $1 $2 $3" | tee -a seed/taps.log; adb shell input tap "$2" "$3"; }

# ---- gate helpers: is a next-stop sheet on screen? ----
sheet_markers() {
  python3 - "$1" <<'PYX'
import sys, re
try:
    xml = open(sys.argv[1], encoding='utf-8').read()
except Exception:
    print("no-dump"); raise SystemExit
keys = ['التسليم', 'فاتورة الطلب', 'العميل', 'المسافة', 'الوقت المتوقع', 'الطلب', 'تأكيد التسليم']
hits = []
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    cd = re.search(r'content-desc="([^"]*)"', tag)
    label = ((t.group(1) if t else '') + ' ' + (cd.group(1) if cd else '')).strip()
    for k in keys:
        if k in label:
            hits.append(k); break
seen = []
for h in hits:
    if h not in seen: seen.append(h)
print('sheet=%s markers=%s' % ('opened' if seen else 'not-found', ','.join(seen) if seen else '-'))
PYX
}

adb shell settings put global hide_error_dialogs 1 || true
adb logcat -c || true
for t in 1 2 3; do curl -fsSL -m 180 -o app.apk "$APK" && break; sleep 5; done
echo "size=$(stat -c %s app.apk) want=$WANT_SIZE" | tee seed/apk-size.txt
echo "sha=$(sha256sum app.apk | awk '{print $1}') want=$WANT_SHA" | tee seed/apk-sha.txt
adb install -r app.apk > seed/install.txt 2>&1 || true
cat seed/install.txt
adb shell dumpsys package $PKG | grep -E 'versionName|versionCode' | head -3 | tee seed/version.txt || true

# ---- HARD GATE: ART must accept every class in the build ----
# 18381/18383/18384 shipped a NavSession.push the verifier rejects on real devices
# (copy-cat2 v47<-v5 Double/Boolean) while this API-34 emulator accepted it.
# Force verification, then launch once so the class loader touches the nav classes.
adb shell cmd package compile -m verify -f $PKG > seed/verify-compile.txt 2>&1 || true
adb logcat -c || true
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > seed/verify-launch.txt 2>&1 || true
sleep 10
adb exec-out screencap -p > seed/00-verify-launch.png || true
adb logcat -d > seed/verify-logcat.txt 2>/dev/null || true
VREJ=$(grep -c 'Verifier rejected class' seed/verify-logcat.txt 2>/dev/null || echo 0)
echo "$VREJ" > seed/verify-rejected.txt
echo "verifier_rejected=$VREJ" | tee -a seed/taps.log
grep 'Verifier rejected class' seed/verify-logcat.txt | head -5 > seed/verify-rejected-lines.txt 2>&1 || true
adb shell am force-stop $PKG || true
adb shell pm grant $PKG android.permission.ACCESS_FINE_LOCATION || true
adb shell pm grant $PKG android.permission.ACCESS_COARSE_LOCATION || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb emu geo fix 31.2357 30.0444 || true
sleep 2

adb shell am start -W -n $PKG/.MainActivity > seed/launch.txt 2>&1 || true
cat seed/launch.txt
# the app may show a map-download screen first; wait for the login form (EditText fields)
LOGIN_OK=0
for i in $(seq 1 30); do
  sleep 10
  dump 01
  if grep -q 'android.widget.EditText' seed/ui-01.xml; then LOGIN_OK=1; echo "login form after $((i*10))s" | tee seed/login-wait.txt; break; fi
done
[ "$LOGIN_OK" = 0 ] && echo "no login form after 300s" | tee seed/login-wait.txt
adb exec-out screencap -p > seed/01-start.png || true
echo "creds: phone_len=${#RIDER_PHONE} pass_len=${#RIDER_PASSWORD}" | tee seed/creds-len.txt

# ---- login (no xtrace around the secret) ----
set +x
python3 - <<'PY' > /tmp/fields.txt 2>&1
import re
x = open('seed/ui-01.xml', encoding='utf-8').read()
out = []
for m in re.finditer(r'<node[^>]*>', x):
    tag = m.group(0)
    cl = re.search(r'class="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if cl and b and cl.group(1) == 'android.widget.EditText':
        x1, y1, x2, y2 = map(int, b.groups())
        out.append(f"{(x1+x2)//2} {(y1+y2)//2}")
print('\n'.join(out))
PY
set -x
cat /tmp/fields.txt
F1=$(sed -n '1p' /tmp/fields.txt); F2=$(sed -n '2p' /tmp/fields.txt)
if [ -n "$F1" ] && [ -n "$RIDER_PHONE" ]; then
  set +x
  tapxy phone $(echo $F1 | cut -d' ' -f1) $(echo $F1 | cut -d' ' -f2)
  sleep 1
  adb shell input text "$RIDER_PHONE"
  sleep 1
  tapxy pass $(echo $F2 | cut -d' ' -f1) $(echo $F2 | cut -d' ' -f2)
  sleep 1
  adb shell input text "$(printf '%s' "$RIDER_PASSWORD" | sed 's/ /%s/g')"
  sleep 1
  adb shell input keyevent 111 || true
  set -x
  sleep 2
  dump 02
  adb exec-out screencap -p > seed/02-login-filled.png || true
  P=$(python3 - seed/ui-02.xml "دخول" <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and t.group(1).strip() == sys.argv[2]:
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
  echo "login button: $P" | tee -a seed/taps.log
  [ -n "$P" ] && adb shell input tap $P || true
  sleep 10
else
  { [ -z "$F1" ] && echo "no phone field on screen"; [ -z "$RIDER_PHONE" ] && echo "RIDER_PHONE empty in env"; } | tee seed/no-creds.txt
fi
dump 03
adb exec-out screencap -p > seed/03-after-login.png || true
adb shell pidof $PKG | tee seed/pid-03.txt || true

for i in $(seq 1 12); do
  sleep 10
  dump 04
  grep -q 'android.widget.EditText' seed/ui-04.xml || { echo "form gone after $((i*10))s" | tee seed/after-login.txt; break; }
done
# D-002: read the keyboard state as the app left it, BEFORE we touch it
adb shell dumpsys input_method 2>/dev/null | grep -m1 -o 'mInputShown=[a-z]*' | tee seed/keyboard-natural.txt || true
adb shell dumpsys window 2>/dev/null | grep -m1 -o 'mCurrentFocus=[^ ]*' | tee seed/focus-natural.txt || true
# the soft keyboard from the login form covers the lower half of the map: hide it
adb shell input keyevent 4 || true
sleep 2
adb shell dumpsys input_method 2>/dev/null | grep -m1 -o 'mInputShown=[a-z]*' | tee seed/keyboard.txt || true
adb exec-out screencap -p > seed/04-map-after-login.png || true
# dismiss a location dialog if it shows up
P=$(python3 - seed/ui-04.xml "While using the app" <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and t.group(1).strip() == sys.argv[2]:
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
[ -n "$P" ] && tapxy perm $(echo $P | cut -d' ' -f1) $(echo $P | cut -d' ' -f2) || true
sleep 6
dump 05
adb exec-out screencap -p > seed/05-map.png || true
grep -o 'content-desc="[^"]*"' seed/ui-05.xml | grep -viE 'Showing a Map|Attribution' | head -20 > seed/map-markers.txt 2>&1 || true

# zoom out twice -> stations should still show when zoomed out
adb shell input swipe 300 1200 900 1200 300 || true
adb shell input swipe 300 1200 900 1200 300 || true
sleep 4
dump 06
adb exec-out screencap -p > seed/06-zoom-out.png || true
# zoom in twice
adb shell input swipe 900 1200 300 1200 300 || true
adb shell input swipe 900 1200 300 1200 300 || true
sleep 4
dump 07
adb exec-out screencap -p > seed/07-zoom-mid.png || true
# zoom in more
adb shell input swipe 900 1200 200 1200 300 || true
adb shell input swipe 900 1200 200 1200 300 || true
sleep 4
dump 08
adb exec-out screencap -p > seed/08-zoom-in.png || true

# notifications
adb shell cmd statusbar expand-notifications || true
sleep 3
dump 09
adb exec-out screencap -p > seed/09-notifications.png || true
adb shell cmd statusbar collapse || true
sleep 2

# capsule (the "الطلبات: x من y" pill at the top) -> expanded card, found by its content-desc
CAP=$(python3 - seed/ui-05.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    cd = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if cd and b and 'الطلبات' in cd.group(1):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
if [ -n "$CAP" ]; then echo "capsule: $CAP" | tee -a seed/taps.log; adb shell input tap $CAP || true; else echo "capsule not found, fallback tap" | tee -a seed/taps.log; adb shell input tap 613 223 || true; fi
sleep 5
dump 10
adb exec-out screencap -p > seed/10-capsule-tap.png || true

# ---- start the shift if the app is showing «ابدأ العمل» (test account only) ----
# always search a FRESH dump, and clamp to the screen: a stale dump gave a y off-screen before
H=$(adb shell wm size 2>/dev/null | grep -oE '[0-9]+x[0-9]+' | head -1 | cut -dx -f2)
[ -z "$H" ] && H=1600
for try in $(seq 1 12); do
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  adb pull /sdcard/u.xml seed/ui-05s0.xml >/dev/null 2>&1 || true
  SW=$(python3 - seed/ui-05s0.xml "$H" <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
H = int(sys.argv[2])
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and t.group(1).strip() in ('ابدأ العمل', 'بدء العمل'):
        x1, y1, x2, y2 = map(int, b.groups())
        cy = (y1 + y2) // 2
        if 0 < cy < H:
            print((x1 + x2) // 2, cy)
            break
PYX
)
  if [ -z "$SW" ]; then echo "shift-start button gone (try $try)" | tee -a seed/taps.log; break; fi
  echo "shift start: $SW try=$try" | tee -a seed/taps.log
  adb logcat -c || true
  adb shell input tap $SW || true
  sleep 1
  adb exec-out screencap -p > seed/05s-toast-$try.png || true
  sleep 2
  adb logcat -d -t 300 > seed/logcat-shift-$try.txt 2>/dev/null || true
  grep -iE 'shift|day_open|PT4|error|exception' seed/logcat-shift-$try.txt | tail -15 >> seed/taps.log || true
  sleep 3
  adb exec-out screencap -p > seed/05s-after-shift-start-$try.png || true
done
# wait up to 120s for orders to land (pill should stop reading 0 من 0)
for i in $(seq 1 12); do
  sleep 10
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  adb pull /sdcard/u.xml seed/ui-05w.xml >/dev/null 2>&1 || true
  PILL=$(grep -o 'content-desc="الطلبات: [^"]*"' seed/ui-05w.xml 2>/dev/null | head -1)
  echo "pill@$((i*10))s: $PILL" | tee -a seed/taps.log
  case "$PILL" in *"0 من 0"*) continue;; esac
  [ -n "$PILL" ] && break
done
adb exec-out screencap -p > seed/05w-orders.png || true


# ---- GATE STEP 3: next-stop sheet WITHOUT a route (before navigation starts) ----
adb logcat -c || true
CARDP=""
for ctry in 1 2 3; do
  dump 05c
  CARDP=$(python3 - seed/ui-05c.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
best = None
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    cd = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b: continue
    label = ((t.group(1) if t else '') + ' ' + (cd.group(1) if cd else '')).strip()
    if any(k in label for k in ('الطلبات', 'طلب', 'التوصيل', 'مندوب')) and 'الطلبات: 0 من 0' not in label:
        x1, y1, x2, y2 = map(int, b.groups())
        if y1 > 60:
            best = ((x1 + x2) // 2, (y1 + y2) // 2); break
if best: print(best[0], best[1])
PYX
)
  [ -n "$CARDP" ] && break
  sleep 4
done
echo "order card target: ${CARDP:-NOTFOUND}" | tee -a seed/taps.log
[ -n "$CARDP" ] && adb shell input tap $CARDP || true
sleep 6
dump 05cr
adb exec-out screencap -p > seed/05cr-sheet-no-route.png || true
SHEET_NOROUTE=$(sheet_markers seed/ui-05cr.xml)
echo "sheet_no_route: $SHEET_NOROUTE" | tee -a seed/taps.log
grep -c 'FATAL EXCEPTION' <(adb logcat -d 2>/dev/null) > seed/fatal-no-route.txt 2>/dev/null || echo 0 > seed/fatal-no-route.txt
adb logcat -d 2>/dev/null | grep -A20 'FATAL EXCEPTION' | head -40 > seed/crash-no-route.txt 2>/dev/null || true
# ---- open the ORDER DETAIL screen for the test order and look for the admin note ----
ROW=""
for rtry in 1 2 3; do
  dump 05cr
  ROW=$(python3 - seed/ui-05cr.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and ('TEST-GUARD' in t.group(1) or 'Rider Guard' in t.group(1)):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
  [ -n "$ROW" ] && break
  sleep 4
done
echo "order row target: ${ROW:-NOTFOUND}" | tee -a seed/taps.log
[ -n "$ROW" ] && adb shell input tap $ROW || true
sleep 6
dump 05d
adb exec-out screencap -p > seed/05d-order-detail.png || true
NOTE_DETAIL=no-dump
if [ -f seed/ui-05d.xml ]; then
  if grep -q 'ملاحظة تجربة' seed/ui-05d.xml; then NOTE_DETAIL=rendered; else NOTE_DETAIL=not-rendered; fi
fi
echo "admin_note_on_detail: $NOTE_DETAIL" | tee -a seed/taps.log
grep -o 'text="[^"]*"' seed/ui-05d.xml 2>/dev/null | head -40 > seed/detail-texts.txt 2>&1 || true
# keep the order card open: the ➤ control sits on the card itself
sleep 2
dump 05e
adb exec-out screencap -p > seed/05e-card-open.png || true

# keep a live GPS fix flowing: without one lastLat is NaN and setFollow bails (ov81 no-route-or-lastLat-nan)
( while true; do adb emu geo fix 30.957 29.977 >/dev/null 2>&1; sleep 2; done ) &
GPSLOOP=$!
echo "gps feeder pid=$GPSLOOP" | tee -a seed/taps.log

# ---- start navigation: the ➤ control on the map (fresh dump + retry: the FAB moves when the order card opens) ----
for ntry in 1 2 3 4; do
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  adb pull /sdcard/u.xml seed/ui-05n.xml >/dev/null 2>&1 || true
  NAV=$(python3 - seed/ui-05n.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    cd = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not b:
        continue
    label = ((t.group(1) if t else '') + ' ' + (cd.group(1) if cd else '')).strip()
    if '➤' in label or 'بدء الملاحة' in label or 'اتجه' in label:
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
  if [ -n "$NAV" ]; then
    echo "nav fab: $NAV try=$ntry" | tee -a seed/taps.log
    adb shell input tap $NAV || true
  else
    echo "nav fab gone (try $ntry)" | tee -a seed/taps.log
    break
  fi
  sleep 7
  adb exec-out screencap -p > seed/11-nav-try-$ntry.png || true
done
# dismiss system dialogs that cover navigation (e.g. "Let app always run in background?")
for k in 1 2 3; do
  dump 11
  DLG=$(python3 - seed/ui-11.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and t.group(1).strip() in ('Allow', 'السماح', 'Deny'):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
  if [ -n "$DLG" ]; then echo "dismiss dialog: $DLG" | tee -a seed/taps.log; adb shell input tap $DLG || true; sleep 2; else break; fi
done
sleep 4
dump 12
adb exec-out screencap -p > seed/12-nav-start.png || true

# ---- GATE STEP 4: next-stop sheet WITH a route (navigation is running) ----
sleep 3
dump 12s
adb exec-out screencap -p > seed/12s-sheet-with-route.png || true
SHEET_ROUTE=$(sheet_markers seed/ui-12s.xml)
echo "sheet_with_route: $SHEET_ROUTE" | tee -a seed/taps.log
adb logcat -d 2>/dev/null | grep -c 'FATAL EXCEPTION' > seed/fatal-with-route.txt 2>/dev/null || echo 0 > seed/fatal-with-route.txt
adb logcat -d 2>/dev/null | grep -A20 'FATAL EXCEPTION' | head -40 > seed/crash-with-route.txt 2>/dev/null || true

# leave follow mode by finding the overview control by its accessibility label (never fixed coords)
OV=""
for try in 1 2 3 4 5 6 7 8; do
  dump 12x
  OV=$(python3 - seed/ui-12x.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    cd = re.search(r'content-desc="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if cd and b and cd.group(1).strip() == 'الملاحة':
        x1, y1, x2, y2 = map(int, b.groups())
        if x1 > 800:            # the right-hand control column, not the top banner
            print((x1 + x2) // 2, (y1 + y2) // 2)
            break
PYX
)
  [ -n "$OV" ] && break
  sleep 4
done
echo "overview control: ${OV:-NOTFOUND} try=$try" | tee -a seed/taps.log
adb logcat -d > seed/logcat-live.txt 2>/dev/null || true
if [ -n "$OV" ]; then
  X=$(echo $OV | cut -d' ' -f1); Y=$(echo $OV | cut -d' ' -f2)
  adb shell input touchscreen tap $X $Y || true
  sleep 1
  adb shell input swipe $X $Y $X $Y 150 || true
  sleep 1
  adb shell input tap $X $Y || true
else
  adb shell input tap 980 1733 || true
fi
sleep 5
grep -E 'nav-camera-mode|overview padding' seed/logcat-live.txt 2>/dev/null | tail -5 > seed/nav-camera.txt || true
dump 12b
adb exec-out screencap -p > seed/12b-nav-overview.png || true
grep -o 'content-desc="[^"]*"' seed/ui-12b.xml | head -20 > seed/overview-controls.txt 2>&1 || true
sleep 3
dump 12c
adb exec-out screencap -p > seed/12c-nav-overview2.png || true
grep -o 'text="[^"]*"' seed/ui-12.xml | head -30 > seed/banner-12.txt 2>&1 || true
sleep 12
dump 13
adb exec-out screencap -p > seed/13-nav-later.png || true
grep -o 'text="[^"]*"' seed/ui-13.xml | head -30 > seed/banner-13.txt 2>&1 || true
adb shell pidof $PKG | tee seed/pid-13.txt || true

# ---- station circles need follow OFF: a long pan, then shoot immediately ----
adb logcat -c || true
adb shell input swipe 540 1750 540 550 250 || true
sleep 1
dump 14
adb exec-out screencap -p > seed/14-pan-1s.png || true
sleep 2
dump 14b
adb exec-out screencap -p > seed/14b-pan-3s.png || true
# a second, diagonal pan if the camera snapped back
adb shell input swipe 800 1600 300 900 250 || true
sleep 1
dump 14c
adb exec-out screencap -p > seed/14c-pan2-1s.png || true
sleep 3
dump 14d
adb exec-out screencap -p > seed/14d-pan2-4s.png || true
grep -o 'text="[^"]*"' seed/ui-14b.xml | head -20 > seed/after-pan-text.txt 2>&1 || true
# what the app itself says the camera/overview did after a user pan
adb logcat -d 2>/dev/null | grep -E 'nav-camera-mode|overview padding|nav-stations|nav-pause|nav-resume|ov81' | tail -25 > seed/nav-camera-pan.txt || true
# 18381 diagnostics: ov81 explains the tap + any early return reason
adb logcat -d 2>/dev/null | grep -E 'ov81' | tail -40 > seed/ov81.txt || true
# what the app says about follow/overview after the manual overview-control tap
adb logcat -d 2>/dev/null | grep -E 'nav-camera-mode|overview padding|ov81' | tail -25 > seed/ov81-after-control.txt || true

# ---- notifications step removed: it could end the shift; not needed for D-003/D-004 ----

# ---- D-004: after leaving navigation there must still be a next-order card and 6 orders ----
{ echo "--- ui-17 (after back, out of nav) ---"; grep -o 'text="[^"]*"' seed/ui-17.xml | head -40; } > seed/next-order-check.txt 2>&1 || true
{ echo "--- no-next-order text present? ---"; grep -c 'لا يوجد طلب تالي' seed/ui-17.xml seed/ui-19.xml seed/ui-13.xml 2>/dev/null || true; } >> seed/next-order-check.txt 2>&1 || true
{ echo "--- order count strings ---"; grep -oE '[0-9]+ من [0-9]+ طلبات?' seed/ui-17.xml seed/ui-19.xml 2>/dev/null | head -5 || true; } >> seed/next-order-check.txt 2>&1 || true

kill $GPSLOOP 2>/dev/null || true

# ---- close what we opened ----
adb shell input keyevent 4 || true
sleep 3
dump 19
adb exec-out screencap -p > seed/19-after-back.png || true
END=$(python3 - seed/ui-19.xml <<'PYX'
import sys, re
xml = open(sys.argv[1], encoding='utf-8').read()
for m in re.finditer(r'<node[^>]*>', xml):
    tag = m.group(0)
    t = re.search(r'text="([^"]*)"', tag)
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if t and b and any(k in t.group(1) for k in ('إنهاء الملاحة', 'إنهاء المناوبة', 'خروج', 'إنهاء')):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PYX
)
# test shift is deliberately LEFT OPEN (parent order: let it expire, do not close it)
if [ -n "$END" ]; then echo "end control seen but NOT tapped (keep shift open): $END" | tee -a seed/taps.log; else echo "no end/logout control visible" | tee seed/logout.txt; fi


# ---- gate summary: the four flows, in one table ----
{
  echo "flow|result|evidence"
  echo "boot-launch|$( [ -f seed/pid-03.txt ] && echo ok || echo unknown )|seed/pid-03.txt"
  echo "map-reached|$( [ -f seed/ui-05.xml ] && grep -q 'content-desc' seed/ui-05.xml && echo ok || echo unknown )|seed/05-map.png seed/ui-05.xml"
  echo "shift-open|$( grep -q 'shift start' seed/taps.log && echo ok || echo unknown )|seed/taps.log seed/05s-after-shift-start-*.png"
  echo "orders-loaded|$( grep -qE 'الطلبات: [1-9]' seed/taps.log && echo ok || echo unknown )|seed/taps.log seed/05w-orders.png"
  echo "sheet-no-route|${SHEET_NOROUTE:-unknown}|seed/05cr-sheet-no-route.png seed/ui-05cr.xml"
  echo "admin-note-on-detail|${NOTE_DETAIL:-unknown}|seed/05d-order-detail.png seed/detail-texts.txt"
  echo "sheet-with-route|${SHEET_ROUTE:-unknown}|seed/12s-sheet-with-route.png seed/ui-12s.xml"
  echo "art-verifier|rejected=${VREJ:-?}|seed/verify-rejected-lines.txt"
  echo "fatal-total|$(cat seed/fatal-count.txt 2>/dev/null)|seed/crash.txt"
  echo "apk-sha|$(sed -n 's/^sha=//p' seed/apk-sha.txt 2>/dev/null | cut -d' ' -f1)|seed/apk-sha.txt"
} > seed/steps-summary.txt 2>&1
cat seed/steps-summary.txt

adb logcat -d > seed/logcat.txt || true
grep -c 'FATAL EXCEPTION' seed/logcat.txt | tee seed/fatal-count.txt || true
grep -A25 'FATAL EXCEPTION' seed/logcat.txt > seed/crash.txt 2>/dev/null || true
grep -n 'nav-stations\|dest-nav go\|nav-start' seed/logcat.txt | head -20 > seed/nav-lines.txt 2>&1 || true
sha256sum seed/*.png | tee seed/png-hashes.txt || true
if [ "${VREJ:-0}" = "0" ]; then
  echo DONE | tee seed/DONE.txt
else
  echo "VERIFIER-REJECTED=$VREJ build rejected, no publish" | tee seed/VERIFY-FAIL.txt
fi
