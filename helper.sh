#!/bin/bash
# PS5 Link 1.0 — session-only sharing, administered through a native macOS prompt.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
SESSION=/private/var/run/local.ps5link.session
LABEL=local.ps5link.session
CONTROL_LOCK=/private/var/run/local.ps5link.control
ANCHOR=com.apple/ps5link
MAC_IP=192.168.73.1
PS5_IP=192.168.73.2
CAFFEINATE_PID=""
OBSERVER_PID=""

fail() { printf '%s\n' "$*" >&2; return 1; }
valid_interface() { [[ "$1" =~ ^en[0-9]+$ ]]; }
field() {
  local value=""
  if [ -f "$SESSION/$1" ]; then IFS= read -r value < "$SESSION/$1" || true; fi
  printf '%s' "$value"
}
put() { printf '%s\n' "$2" > "$SESSION/$1"; }
status() {
  printf 'phase=%s\nmessage=%s\nupdated=%s\nlan=%s\nwifi=%s\n' \
    "$1" "$2" "$(date +%s)" "$(field current_lan)" "$(field wifi)" > "$SESSION/status.tmp"
  chmod 644 "$SESSION/status.tmp"
  mv -f "$SESSION/status.tmp" "$SESSION/status"
}
builtin_sharing() {
  local enabled preferences=/Library/Preferences/SystemConfiguration/com.apple.nat.plist
  # PlistBuddy emits an extra message for an absent file; a new Mac may have none.
  [ -f "$preferences" ] || { printf '0\n'; return; }
  enabled=$(/usr/libexec/PlistBuddy -c 'Print :NAT:Enabled' "$preferences" 2>/dev/null || printf '0\n')
  # PlistBuddy prints Boolean values as true/false, integers as 1/0.
  # Normalize here so startup, recovery, and cleanup use the same interpretation.
  case "$enabled" in
    0|false) printf '0\n' ;;
    *) printf '1\n' ;; # Enabled or unrecognized: preserve the conflict guard.
  esac
}
select_auto_adapter() { "$SESSION/NetworkWatch" --select-adapter "$(field mac)"; }
adapter_mac() { ifconfig "$1" 2>/dev/null | awk '/ether / {mac=tolower($2)} END {print mac}'; }
find_adapter() {
  local iface target
  target=$(field mac)
  iface=$(field current_lan)
  if valid_interface "$iface" && [ "$(adapter_mac "$iface")" = "$target" ]; then
    printf '%s\n' "$iface"; return 0
  fi
  for iface in $(ifconfig -l); do
    valid_interface "$iface" || continue
    if [ "$(adapter_mac "$iface")" = "$target" ]; then printf '%s\n' "$iface"; return 0; fi
  done
  return 1
}

# Only this app's NAT rules, IP alias, PF reference and PS5 states are removed.
deactivate() {
  local iface failed=0
  iface=$(field current_lan)
  if [ -f "$SESSION/nat_owned" ]; then
    pfctl -a "$ANCHOR" -F nat >/dev/null 2>&1 && rm -f "$SESSION/nat_owned" || failed=1
    pfctl -k "$PS5_IP" >/dev/null 2>&1 || true
  fi
  if [ -f "$SESSION/ip_owned" ] && valid_interface "$iface"; then
    if [ "$(adapter_mac "$iface")" = "$(field mac)" ] && ifconfig "$iface" 2>/dev/null | grep -F "inet $MAC_IP " >/dev/null; then
      ifconfig "$iface" inet "$MAC_IP" -alias || failed=1
    fi
    [ "$failed" -ne 0 ] || rm -f "$SESSION/ip_owned"
  fi
  return "$failed"
}
cleanup() {
  local token failed=0
  if [ -n "$CAFFEINATE_PID" ]; then kill "$CAFFEINATE_PID" 2>/dev/null || true; fi
  if [ -n "$OBSERVER_PID" ]; then kill "$OBSERVER_PID" 2>/dev/null || true; fi
  deactivate || failed=1
  token=$(field pf_token)
  if [[ "$token" =~ ^[0-9]+$ ]]; then
    pfctl -X "$token" >/dev/null 2>&1 && rm -f "$SESSION/pf_token" || failed=1
  fi
  if [ "$(field old_forwarding)" = 0 ] && [ -f "$SESSION/forwarding_owned" ]; then
    # Don't undo a sharing service that someone enabled during our session.
    if [ "$(builtin_sharing)" = 0 ]; then
      sysctl -w net.inet.ip.forwarding=0 >/dev/null && rm -f "$SESSION/forwarding_owned" || failed=1
    fi
  fi
  return "$failed"
}
on_worker_exit() {
  local code=$?
  trap - EXIT TERM INT HUP
  set +e
  if cleanup; then
    if [ -f "$SESSION/enabled" ]; then status retrying 'Recovering the sharing service…';
    else status stopped 'Sharing is off.'; fi
  else
    status error 'Cleanup needs attention. Click Stop again, or restart the Mac.'
  fi
  exit "$code"
}

activate() {
  local lan=$1 wifi=$2
  put current_lan "$lan"
  touch "$SESSION/ip_owned"
  ifconfig "$lan" inet "$MAC_IP" netmask 255.255.255.0 alias
  touch "$SESSION/nat_owned"
  load_nat "$wifi"
}
load_nat() {
  printf 'nat on %s inet from %s/32 to any -> (%s)\n' "$1" "$PS5_IP" "$1" | pfctl -a "$ANCHOR" -N -f -
}
start_notifications() {
  exec 9< <("$SESSION/NetworkWatch")
  OBSERVER_PID=$!
}
next_event() { IFS= read -r -u 9; }

worker() {
  local wifi lan active_lan="" route_iface ip raw token selection selected_mac selection_code
  [ -f "$SESSION/enabled" ] || return 0
  trap on_worker_exit EXIT
  trap 'exit 0' TERM INT HUP
  cleanup || fail 'Could not recover the previous session.'
  wifi=$(field wifi)
  valid_interface "$wifi" || fail 'Invalid Wi-Fi interface.'
  raw=$(pfctl -E 2>&1)
  token=$(printf '%s\n' "$raw" | awk '/Token[[:space:]]*:/ {print $NF}')
  [[ "$token" =~ ^[0-9]+$ ]] || fail "Could not obtain a PF reference: $raw"
  put pf_token "$token"
  if [ "$(field old_forwarding)" = 0 ]; then touch "$SESSION/forwarding_owned"; fi
  sysctl -w net.inet.ip.forwarding=1 >/dev/null
  caffeinate -i -w $$ &
  CAFFEINATE_PID=$!
  start_notifications

  while [ -f "$SESSION/enabled" ] && next_event; do
    selection_code=0
    if [ "$(field mode)" = auto ]; then
      selection=$(select_auto_adapter) || selection_code=$?
      lan=""
      if [ "$selection_code" = 0 ]; then
        read -r lan selected_mac <<< "$selection"
        valid_interface "$lan" && [[ "$selected_mac" =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]] || fail 'Invalid automatic adapter selection.'
        if [ "$selected_mac" != "$(field mac)" ]; then
          # Release ownership on the old adapter before remembering its replacement.
          deactivate; active_lan=""
          put mac "$selected_mac"
          put current_lan "$lan"
        fi
      fi
    else
      lan=$(find_adapter || true)
    fi
    route_iface=$(route -n get 1.1.1.1 2>/dev/null | awk '/interface:/ {print $2}' || true)
    ip=$(ipconfig getifaddr "$wifi" 2>/dev/null || true)
    if [ "$(builtin_sharing)" != 0 ]; then
      deactivate; active_lan=""
      status waiting 'Turn off macOS Internet Sharing to resume.'
    elif [ "$selection_code" = 3 ]; then
      deactivate; active_lan=""
      status waiting 'Multiple Ethernet connections detected. Stop sharing and choose the PS5 adapter.'
    elif [ -z "$lan" ]; then
      deactivate; active_lan=""
      if [ "$(field mode)" = auto ]; then
        status waiting 'Connect the PS5 Ethernet cable. Automatic selection is waiting for one suitable connection.'
      else
        status waiting 'Reconnect the selected Ethernet adapter or monitor.'
      fi
    elif ! ifconfig "$lan" | grep -F 'status: active' >/dev/null; then
      deactivate; active_lan=""
      status waiting 'Check the Ethernet cable and turn on the PS5.'
    elif [ -z "$ip" ] || [[ "$ip" = 169.254.* ]]; then
      deactivate; active_lan=""
      status waiting 'Waiting for the Mac’s Wi-Fi connection.'
    elif [ "$route_iface" != "$wifi" ]; then
      deactivate; active_lan=""
      status waiting 'Wi-Fi must carry internet traffic. Check VPN or other connections.'
    else
      if [ "$active_lan" != "$lan" ] || ! ifconfig "$lan" | grep -F "inet $MAC_IP " >/dev/null; then
        deactivate
        # Never add a router address onto an adapter already serving another LAN.
        if ifconfig "$lan" | awk '/inet / {print $2}' | grep -Ev "^(169\.254\.|192\.168\.73\.1$)" | grep . >/dev/null; then
          status waiting 'The selected adapter is connected to another network. Connect it only to the PS5.'
          continue
        fi
        activate "$lan" "$wifi"
        active_lan=$lan
      fi
      # Repair our own rule if another service reloaded PF; never reload global rules.
      if ! pfctl -a "$ANCHOR" -s nat 2>/dev/null | grep -F "$PS5_IP" >/dev/null; then
        load_nat "$wifi"
      fi
      if [ "$(sysctl -n net.inet.ip.forwarding)" != 1 ]; then sysctl -w net.inet.ip.forwarding=1 >/dev/null; fi
      status ready 'Sharing is active. Confirm internet access on the PS5.'
    fi
  done
}

ensure_session_directory() {
  [ ! -L "$SESSION" ] || fail 'Unsafe session directory: symbolic link.'
  if [ -e "$SESSION" ]; then
    [ -d "$SESSION" ] && [ "$(stat -f %u "$SESSION")" = 0 ] || fail 'Session directory must belong to root.'
    [ "$(stat -f %Lp "$SESSION")" = 755 ] || fail 'Unexpected session directory permissions.'
  else
    mkdir -m 755 "$SESSION"
  fi
}

start() {
  local lan=$1 wifi mac resources mode=manual
  resources=$(cd "$(dirname "$0")" && pwd)
  [ -x "$resources/NetworkWatch" ] || fail 'The app’s network observer is missing. Copy the complete app bundle.'
  if [ "$lan" = auto ]; then mode=auto; else valid_interface "$lan" || fail 'Select an Ethernet adapter.'; fi
  if launchctl print "system/$LABEL" >/dev/null 2>&1; then
    printf 'Sharing is already running. Stop it before changing adapters.\n'; return 0
  fi
  [ ! -d /var/run/codex-ps5-sharing.lock ] || fail 'The old sharing script is still running. Press Return in its Terminal window first, then click Start again.'
  [ "$(builtin_sharing)" = 0 ] || fail 'Turn off System Settings → General → Sharing → Internet Sharing first.'
  wifi=$(networksetup -listallhardwareports | awk '/Hardware Port: (Wi-Fi|AirPort)$/ {found=1;next} found && /Device:/ {print $2;found=0}')
  valid_interface "$wifi" || fail 'No Wi-Fi interface was found on this Mac.'
  [ "$lan" != "$wifi" ] || fail 'The output adapter cannot be Wi-Fi.'
  if [ "$mode" = auto ]; then
    mac=$(field mac)
    lan=""
  else
    mac=$(adapter_mac "$lan")
    [[ "$mac" =~ ^([0-9a-f]{2}:){5}[0-9a-f]{2}$ ]] || fail 'The selected Ethernet adapter is no longer attached.'
    if ifconfig "$lan" | awk '/inet / {print $2}' | grep -Ev '^169\.254\.' | grep . >/dev/null; then
      fail 'This adapter already has a network address. Stop other sharing tools and connect it only to the PS5.'
    fi
  fi
  if netstat -rn -f inet | grep -E '^192\.168\.73([./[:space:]]|$)' >/dev/null; then
    fail '192.168.73.0/24 is already in use on this Mac. This setup needs a different subnet.'
  fi
  pfctl -s nat 2>/dev/null | grep -F 'nat-anchor "com.apple/*"' >/dev/null || fail 'The standard Apple NAT anchor is missing. Existing firewall rules were left untouched.'
  [ -z "$(pfctl -a "$ANCHOR" -s nat 2>/dev/null)" ] || fail 'A previous PS5 Link rule remains. Click Stop once, then Start.'
  ensure_session_directory
  cleanup || fail 'Previous cleanup failed. Click Stop again or restart the Mac.'
  put mode "$mode"
  put wifi "$wifi"
  put mac "$mac"
  put current_lan "$lan"
  put old_forwarding "$(sysctl -n net.inet.ip.forwarding)"
  # launchd uses a root-owned copy, so moving or deleting the app cannot change its running code.
  cp "$0" "$SESSION/helper.sh"
  chown root:wheel "$SESSION/helper.sh"
  chmod 700 "$SESSION/helper.sh"
  cp "$resources/NetworkWatch" "$SESSION/NetworkWatch"
  chown root:wheel "$SESSION/NetworkWatch"
  chmod 700 "$SESSION/NetworkWatch"
  cat > "$SESSION/job.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$SESSION/helper.sh</string><string>worker</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>ThrottleInterval</key><integer>10</integer><key>ExitTimeOut</key><integer>15</integer>
<key>StandardOutPath</key><string>$SESSION/worker.log</string>
<key>StandardErrorPath</key><string>$SESSION/worker.log</string>
<key>Umask</key><integer>18</integer>
</dict></plist>
EOF
  chmod 644 "$SESSION/job.plist"
  : > "$SESSION/worker.log"
  chmod 644 "$SESSION/worker.log"
  touch "$SESSION/enabled"
  status starting 'Starting the sharing service…'
  if ! launchctl bootstrap system "$SESSION/job.plist"; then
    rm -f "$SESSION/enabled"
    cleanup || true
    status error 'macOS could not start the sharing service.'
    fail 'macOS could not start the sharing service. Open diagnostics for details.'
  fi
  printf 'Sharing started.\n'
}

stop() {
  local worker_pid="" attempts=0
  [ -d "$SESSION" ] || { printf 'Sharing is already off.\n'; return 0; }
  ensure_session_directory
  rm -f "$SESSION/enabled"
  if launchctl print "system/$LABEL" >/dev/null 2>&1; then
    worker_pid=$(launchctl print "system/$LABEL" | awk '/^[[:space:]]*pid = / {print $3; exit}')
    if ! launchctl bootout "system/$LABEL"; then
      status error 'Could not stop the service. Click Stop again or restart the Mac.'
      fail 'Could not stop the sharing service.'
    fi
  fi
  # bootout can return before the worker's EXIT trap finishes. Wait before
  # fallback cleanup so two processes cannot release the same PF reference.
  if [[ "$worker_pid" =~ ^[0-9]+$ ]]; then
    while kill -0 "$worker_pid" 2>/dev/null; do
      attempts=$((attempts + 1))
      if [ "$attempts" -ge 200 ]; then
        status error 'The sharing worker is still stopping. Wait a moment, then click Stop again.'
        return 1
      fi
      sleep 0.1
    done
  fi
  cleanup || { status error 'Cleanup needs attention. Click Stop again or restart the Mac.'; return 1; }
  status stopped 'Sharing is off.'
  printf 'Sharing stopped and temporary changes removed.\n'
}

main() {
  [ "$(id -u)" = 0 ] || fail 'Open PS5 Link and use Start or Stop; macOS will ask for administrator approval.'
  umask 022
  case "${1:-}" in
    worker) ensure_session_directory; worker ;;
    start|stop)
      mkdir -m 700 "$CONTROL_LOCK" 2>/dev/null || fail 'Another Start/Stop operation is in progress. Wait a few seconds.'
      trap 'rmdir "$CONTROL_LOCK" 2>/dev/null || true' EXIT
      if [ "$1" = start ]; then start "${2:-}"; else stop; fi
      ;;
    *) fail 'Unknown operation.' ;;
  esac
}
if [[ "${BASH_SOURCE[0]}" = "$0" ]]; then main "$@"; fi
