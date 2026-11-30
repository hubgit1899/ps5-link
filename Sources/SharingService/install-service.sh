#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
DEST=/Library/PrivilegedHelperTools/local.ps5link.controller
PLIST=/Library/LaunchDaemons/local.ps5link.controller.plist
SOCKET=/private/var/run/local.ps5link.controller.sock
[ "$(id -u)" = 0 ] || exit 1
RESOURCES=$(cd "$(dirname "$0")" && pwd)
# All installed executable files are copied into administrator-owned storage.
if [ -e "$DEST" ] || [ -L "$DEST" ]; then
  [ ! -L "$DEST" ] && [ -d "$DEST" ] && [ "$(stat -f %u "$DEST")" = 0 ] && [ "$(stat -f %Lp "$DEST")" = 755 ] || { echo 'Unsafe service directory.' >&2; exit 1; }
fi
case "${1:-}" in
 install)
  OWNER_UID=${2:-}
  [[ "$OWNER_UID" =~ ^[0-9]+$ ]] && [ "$OWNER_UID" -ge 501 ] || exit 1
  APP="$RESOURCES/../.."
  codesign --verify --deep --strict "$APP"
  HASH=$(codesign -d --verbose=4 "$APP/Contents/MacOS/PS5Link" 2>&1 | sed -n 's/^CDHash=//p')
  [[ "$HASH" =~ ^[0-9a-f]{40}$ ]] || exit 1
  mkdir -p /Library/PrivilegedHelperTools /Library/LaunchDaemons
  STAGE=$(mktemp -d /Library/PrivilegedHelperTools/.ps5link.XXXXXX)
  trap 'rm -rf "$STAGE"' EXIT
  for f in Controller helper.sh NetworkWatch; do
    install -o root -g wheel -m 755 "$RESOURCES/$f" "$STAGE/$f"
  done
  printf '{"uid":%s,"cdhash":"%s"}\n' "$OWNER_UID" "$HASH" > "$STAGE/config.json"
  chown -R root:wheel "$STAGE"
  chmod 600 "$STAGE/config.json"
  chmod 755 "$STAGE"
  codesign --verify --strict "$STAGE/Controller"
  codesign --verify --strict "$STAGE/NetworkWatch"
  # Finish any old session before replacing the controller. Sharing never auto-starts at boot.
  /bin/bash "$RESOURCES/helper.sh" stop
  launchctl bootout system/local.ps5link.controller 2>/dev/null || true
  if [ -e "$DEST" ]; then rm -rf "$DEST"; fi
  mv "$STAGE" "$DEST"
  cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>local.ps5link.controller</string>
<key>ProgramArguments</key><array><string>$DEST/Controller</string></array>
<key>Sockets</key><dict><key>Control</key><dict>
<key>SockPathName</key><string>$SOCKET</string>
<key>SockPathMode</key><integer>438</integer>
<key>SockType</key><string>stream</string>
</dict></dict>
<key>ProcessType</key><string>Background</string>
<key>AssociatedBundleIdentifiers</key><array><string>local.ps5link.app</string></array>
<key>Umask</key><integer>18</integer>
</dict></plist>
PLIST
  chown root:wheel "$PLIST"; chmod 644 "$PLIST"
  launchctl bootstrap system "$PLIST"
  echo 'One-time setup complete.'
  ;;
 uninstall)
  /bin/bash "$RESOURCES/helper.sh" stop
  launchctl bootout system/local.ps5link.controller 2>/dev/null || true
  rm -f "$PLIST" "$SOCKET"
  if [ -d "$DEST" ]; then rm -rf "$DEST"; fi
  echo 'Background service removed.'
  ;;
 *) exit 1 ;;
esac
