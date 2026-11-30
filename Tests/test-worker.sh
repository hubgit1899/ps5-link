#!/bin/bash
# Integration harness: every networking command is replaced by a local fixture.
set -euo pipefail
source "$(dirname "$0")/../Sources/SharingService/helper.sh"
SESSION=$(mktemp -d /tmp/ps5link-test.XXXXXX)
TESTROOT=$SESSION
printf '%s\n' "$SESSION"
put wifi en0
put mac 02:00:00:00:00:11
put current_lan en7
put old_forwarding 0
printf 0 > "$SESSION/step"
printf 0 > "$SESSION/forward"
touch "$SESSION/enabled"
step() { cat "$SESSION/step"; }
record() { printf '%s\n' "$*" >> "$SESSION/calls"; }
status() { printf '%s|%s\n' "$1" "$2" >> "$SESSION/states"; }
builtin_sharing() { if [ "$(step)" = 7 ]; then echo 1; else echo 0; fi; }
ifconfig() {
  local s current
  s=$(step)
  if [ "$s" -ge 2 ]; then current=en12; else current=en7; fi
  if [ "$1" = -l ]; then
    if [ "$s" = 1 ]; then echo en0; else echo "en0 $current"; fi
  elif [ "$#" -gt 1 ]; then
    record "ifconfig $*"
    if [[ "$*" = *-alias* ]]; then rm -f "$SESSION/alias";
    elif [ "${FAIL_ACTIVATE:-0}" = 1 ]; then return 1;
    else echo "$1" > "$SESSION/alias"; fi
  elif [ "$1" = en0 ]; then
    printf 'ether 00:11:22:33:44:55\ninet 10.1.2.3 netmask 0xffffff00\nstatus: active\n'
  elif [ "$1" = "$current" ] && [ "$s" != 1 ]; then
    printf 'ether 02:00:00:00:00:11\nstatus: active\n'
    if [ -f "$SESSION/alias" ] && [ "$(cat "$SESSION/alias")" = "$current" ]; then
      printf 'inet 192.168.73.1 netmask 0xffffff00\n'
    fi
  else return 1; fi
}
pfctl() {
  record "pfctl $*"
  case "$*" in
    '-E') printf 'pf enabled\nToken : 123\n' ;;
    '-X 123') touch "$SESSION/token_released" ;;
    *'-F nat') rm -f "$SESSION/nat" ;;
    *'-N -f -') cat > "$SESSION/nat" ;;
    *'-s nat') cat "$SESSION/nat" 2>/dev/null || true ;;
    '-k 192.168.73.2') : ;;
    *) echo 'Unexpected PF operation' >&2; return 1 ;;
  esac
}
sysctl() {
  record "sysctl $*"
  if [ "$1" = -n ]; then cat "$SESSION/forward";
  else printf '%s' "${2##*=}" > "$SESSION/forward"; fi
}
route() { if [ "$(step)" = 5 ]; then echo 'interface: utun5'; else echo 'interface: en0'; fi; }
ipconfig() { [ "$(step)" != 3 ] || return 1; echo 10.1.2.3; }
caffeinate() { :; }
FIRST_EVENT=1
start_notifications() { :; }
next_event() {
  local n
  if [ "$FIRST_EVENT" = 1 ]; then FIRST_EVENT=0; return 0; fi
  n=$(( $(step) + 1 ))
  printf '%s' "$n" > "$SESSION/step"
  if [ "$n" -ge 9 ]; then rm -f "$SESSION/enabled"; return 1; fi
  return 0
}
worker
