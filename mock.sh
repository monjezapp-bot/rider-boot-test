#!/usr/bin/env bash
# Launcher for the rider agent test.
# Target comes from urls.txt line 1 (same file boot.yml uses), so the test never depends on
# the togo-rider-dl route. The test script itself is the repo copy rider-run.sh; if it is
# missing we fall back to the remote copy as before.
mkdir -p seed
set -x
TARGET=$(sed -n '1p' urls.txt)
{ printf '%s\n' "$TARGET"; } > seed/target-in.txt
echo "target-in: $TARGET" | tee seed/runner.txt
if [ -s rider-run.sh ] && bash -n rider-run.sh; then
  sha256sum rider-run.sh | tee -a seed/runner.txt
  bash rider-run.sh
  exit $?
fi
RUN=https://togo-rider-dl.pages.dev/apk/ichat/run.sh
for t in 1 2 3; do
  curl -fsSL -m 60 -o /tmp/run.sh "$RUN?cb=$(date +%s%N)" && break
  sleep 3
done
if [ -s /tmp/run.sh ] && bash -n /tmp/run.sh; then
  echo "using remote run.sh ($(wc -c < /tmp/run.sh) bytes)" | tee -a seed/runner.txt
  sha256sum /tmp/run.sh | tee -a seed/runner.txt
  bash /tmp/run.sh
else
  echo "RUN.SH MISSING OR INVALID" | tee -a seed/runner.txt
  exit 1
fi
