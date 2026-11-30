#!/bin/bash
set -euo pipefail
source "$(dirname "$0")/../Sources/SharingService/helper.sh"
SESSION=$(mktemp -d /tmp/ps5link-auto-test.XXXXXX)
trap 'rm -rf "$SESSION"' EXIT
put mode auto; put wifi en0; put mac aa:aa:aa:aa:aa:aa; put current_lan en3; put old_forwarding 0
printf 0 > "$SESSION/step"; printf 0 > "$SESSION/forward"; touch "$SESSION/enabled"
step() { cat "$SESSION/step"; }
record() { printf '%s\n' "$*" >> "$SESSION/calls"; }
status() { printf '%s|%s\n' "$1" "$2" >> "$SESSION/states"; }
builtin_sharing() { echo 0; }
select_auto_adapter() {
 case "$(step)" in
  0) echo 'en5 aa:aa:aa:aa:aa:aa' ;;
  1) return 2 ;;
  2) echo 'en12 aa:aa:aa:aa:aa:aa' ;;
  3|5) echo 'en9 bb:bb:bb:bb:bb:bb' ;;
  4) return 3 ;;
 esac
}
ifconfig() {
 if [ "$#" -gt 1 ]; then
  record "ifconfig $*"
  if [[ "$*" = *-alias* ]]; then rm -f "$SESSION/alias_$1"; else touch "$SESSION/alias_$1"; fi
 else
  case "$1" in
   en5|en12) echo 'ether aa:aa:aa:aa:aa:aa' ;;
   en9) echo 'ether bb:bb:bb:bb:bb:bb' ;;
   *) return 1 ;;
  esac
  [ ! -f "$SESSION/alias_$1" ] || echo 'inet 192.168.73.1 netmask 0xffffff00'
  echo 'status: active'
 fi
}
pfctl() {
 record "pfctl $*"
 case "$*" in
  '-E') echo 'Token : 123' ;;
  '-X 123') touch "$SESSION/token_released" ;;
  *'-F nat') rm -f "$SESSION/nat" ;;
  *'-N -f -') cat > "$SESSION/nat" ;;
  *'-s nat') cat "$SESSION/nat" 2>/dev/null || true ;;
  '-k 192.168.73.2') : ;;
  *) return 1 ;;
 esac
}
sysctl() { if [ "$1" = -n ]; then cat "$SESSION/forward"; else printf '%s' "${2##*=}" > "$SESSION/forward"; fi; }
route() { echo 'interface: en0'; }
ipconfig() { echo 10.1.2.3; }
caffeinate() { :; }
start_notifications() { :; }
FIRST_EVENT=1
next_event() {
 if [ "$FIRST_EVENT" = 1 ]; then FIRST_EVENT=0; return 0; fi
 local n=$(( $(step) + 1 )); printf '%s' "$n" > "$SESSION/step"
 if [ "$n" -ge 6 ]; then rm -f "$SESSION/enabled"; return 1; fi
 return 0
}
# Run in a subshell so worker exit cleanup finishes before assertions.
(worker)
python3 - "$SESSION" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);calls=(p/'calls').read_text();states=(p/'states').read_text()
assert states.count('ready|')==4,states
assert 'Automatic selection is waiting' in states,states
assert 'Multiple Ethernet connections detected' in states,states
assert 'ifconfig en3 inet' not in calls,calls
assert calls.index('ifconfig en12 inet 192.168.73.1 -alias') < calls.index('ifconfig en9 inet 192.168.73.1 netmask'),calls
assert (p/'mac').read_text().strip()=='bb:bb:bb:bb:bb:bb'
assert not list(p.glob('alias_*'))
assert not (p/'nat').exists()
assert not (p/'pf_token').exists()
assert (p/'token_released').exists()
assert (p/'forward').read_text()=='0'
print('PASS: auto worker selects connected port, waits, renumbers, releases old adapter before switching, handles ambiguity, resumes, cleans up')
PY
