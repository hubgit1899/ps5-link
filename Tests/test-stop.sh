#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../Sources/SharingService/helper.sh"
SESSION=$(mktemp -d /tmp/ps5link-stop.XXXXXX)
trap 'rm -rf "$SESSION"' EXIT
ensure_session_directory() { :; }
status() { printf '%s\n' "$1" > "$SESSION/result"; }
launchctl() {
  if [ "$1" = print ]; then echo ' pid = 12345';
  elif [ "$1" = bootout ]; then touch "$SESSION/worker-cleaning";
  else return 1; fi
}
kill() { [ -f "$SESSION/worker-cleaning" ]; }
sleep() { rm -f "$SESSION/worker-cleaning"; }
cleanup() { [ ! -f "$SESSION/worker-cleaning" ] || { echo 'Concurrent cleanup detected' >&2; return 1; }; }
stop
[ "$(cat "$SESSION/result")" = stopped ]
echo 'PASS: stop waits for worker cleanup after launchd bootout'
