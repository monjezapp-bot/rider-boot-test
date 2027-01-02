#!/usr/bin/env bash
# Rider gate — Maestro flow: launch, login (test account), orders screen.
# Evidence: one screenshot per step, a screen recording, and the full logcat.
# No xtrace anywhere near the credentials: the password must never reach the log.
set -uo pipefail
STATUS=0
mkdir -p artifacts/screenshots artifacts/maestro

echo "== install ==" | tee artifacts/run.txt
adb install -r rider.apk 2>&1 | tee -a artifacts/run.txt || STATUS=1
adb shell pm list packages | grep -i togo > artifacts/packages.txt 2>&1 || true
adb logcat -c 2>/dev/null || true
adb shell settings put global hide_error_dialogs 1 2>/dev/null || true
adb shell settings put global window_animation_scale 0 2>/dev/null || true

adb shell screenrecord --size 720x1280 --bit-rate 2000000 --time-limit 420 /sdcard/run.mp4 &
REC=$!
sleep 2

# The software-GPU emulator sometimes throws a launcher ANR dialog over the app; it hides the
# login form from the accessibility tree, so dismiss any that appear while the flows run.
( for i in $(seq 1 150); do
    if adb shell dumpsys window windows 2>/dev/null | grep -qiE "Application Not Responding|isn.t responding"; then
      adb shell input keyevent KEYCODE_BACK >/dev/null 2>&1 || true
      echo "anr dismissed (tick $i)" >> artifacts/anr-dismissed.txt
    fi
    sleep 4
  done ) &
ANR=$!

# adb "input text" splits on spaces and silently drops them, so the password is handed to
# Maestro with %s in place of each space; adb turns %s back into a space on the device.
PW_FOR_ADB=$(printf '%s' "${RIDER_TEST_PASSWORD:-}" | sed 's/ /%s/g')
printf '%s' "${RIDER_TEST_PASSWORD:-}" | python3 -c "import sys;s=sys.stdin.read();print(\"pass_len=%d upper=%d lower=%d digit=%d other=%d\"%(len(s),sum(c.isupper() for c in s),sum(c.islower() for c in s),sum(c.isdigit() for c in s),sum(not c.isalnum() for c in s)))" > artifacts/creds-mask.txt

run_flow() { # $1 = flow file, $2 = junit out
  maestro test -e RIDER_TEST_PHONE="${RIDER_TEST_PHONE:-}" -e RIDER_TEST_PASSWORD="$PW_FOR_ADB" \
    --format junit --output "$2" "$1" >> artifacts/run.txt 2>&1
  local rc=$?
  echo "$1 -> exit $rc" | tee -a artifacts/run.txt
  return $rc
}

run_flow maestro/flows/01-launch.yaml artifacts/maestro/01-launch.xml || STATUS=1

if [ -n "${RIDER_TEST_PASSWORD:-}" ]; then
  run_flow maestro/flows/02-login-open.yaml artifacts/maestro/02-login-open.xml || STATUS=1
  # Maestro's inputText drops characters of this password, so the secret is typed with adb here.
  # The app drops the first characters typed straight after focus, so wait, then type in chunks.
  PW=$(printf '%s' "$RIDER_TEST_PASSWORD" | sed 's/ /%s/g')
  sleep 3
  adb shell input text "${PW:0:6}" >> artifacts/run.txt 2>&1 || STATUS=1
  sleep 1
  adb shell input text "${PW:6:6}" >> artifacts/run.txt 2>&1 || STATUS=1
  sleep 1
  adb shell input text "${PW:12}" >> artifacts/run.txt 2>&1 || STATUS=1
  sleep 1
  adb shell input keyevent 111 >> artifacts/run.txt 2>&1 || true
  adb shell uiautomator dump /sdcard/ui-pw.xml > /dev/null 2>&1 || true
  adb pull /sdcard/ui-pw.xml artifacts/ui-pw.xml > /dev/null 2>&1 || true
  python3 - artifacts/ui-pw.xml >> artifacts/run.txt 2>&1 <<'PYX'
import re,sys
try:
    x=open(sys.argv[1],encoding='utf-8').read()
except Exception as e:
    print('pw-check: no dump', e); raise SystemExit
eds=[m.group(0) for m in re.finditer(r'<node[^>]*class="android.widget.EditText"[^>]*>',x)]
for i,tag in enumerate(eds):
    t=re.search(r'text="([^"]*)"',tag)
    print(f'pw-check: EditText{i} len={len(t.group(1)) if t else -1}')
PYX
  adb exec-out screencap -p > artifacts/screenshots/12-ready.png 2>/dev/null || true
  run_flow maestro/flows/03-submit-orders.yaml artifacts/maestro/03-submit-orders.xml || STATUS=1
else
  echo "login flow skipped: no RIDER_TEST_PASSWORD secret" | tee artifacts/maestro/login-skipped.txt
  STATUS=1
fi

# Maestro writes takeScreenshot output next to the flow or under ~/.maestro/tests
cp -f ./*.png artifacts/screenshots/ 2>/dev/null || true
cp -f maestro/*.png artifacts/screenshots/ 2>/dev/null || true
LATEST=$(ls -1dt "$HOME"/.maestro/tests/*/ 2>/dev/null | head -1)
if [ -n "${LATEST:-}" ]; then
  cp -rf "$LATEST" artifacts/maestro/last-test-output 2>/dev/null || true
  find "$LATEST" -name '*.png' -exec cp -f {} artifacts/screenshots/ \; 2>/dev/null || true
fi

kill "$ANR" 2>/dev/null || true
kill -INT "$REC" 2>/dev/null || true
sleep 3
adb pull /sdcard/run.mp4 artifacts/run.mp4 2>/dev/null || true
adb logcat -d -v threadtime > artifacts/logcat.txt 2>/dev/null || true
adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 || true
adb pull /sdcard/ui.xml artifacts/ui-last.xml 2>/dev/null || true

grep -c 'FATAL EXCEPTION' artifacts/logcat.txt > artifacts/fatal-count.txt 2>/dev/null || echo 0 > artifacts/fatal-count.txt
grep -c 'Verification error' artifacts/logcat.txt > artifacts/verify-errors.txt 2>/dev/null || echo 0 > artifacts/verify-errors.txt
{
  echo "flow|exit|screenshots"
  echo "01-launch|$([ -f artifacts/maestro/01-launch.xml ] && echo ran || echo missing)|$(ls artifacts/screenshots/*.png 2>/dev/null | wc -l)"
} > artifacts/steps.txt
cat artifacts/steps.txt
exit $STATUS
