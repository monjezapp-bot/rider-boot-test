#!/usr/bin/env bash
# Launcher: the real test script lives at /apk/ichat/run.sh on our own route, so a new
# script needs a deploy only (no repo edit). Falls back to nothing: fail loud.
mkdir -p seed
set -x
RUN=https://togo-rider-dl.pages.dev/apk/ichat/run.sh
for t in 1 2 3; do
  curl -fsSL -m 60 -o /tmp/run.sh "$RUN?cb=$(date +%s%N)" && break
  sleep 3
done
if [ -s /tmp/run.sh ] && bash -n /tmp/run.sh; then
  echo "using remote run.sh ($(wc -c < /tmp/run.sh) bytes)" | tee seed/runner.txt
  sha256sum /tmp/run.sh | tee -a seed/runner.txt
  bash /tmp/run.sh
else
  echo "REMOTE RUN.SH MISSING OR INVALID" | tee seed/runner.txt
  exit 1
fi
