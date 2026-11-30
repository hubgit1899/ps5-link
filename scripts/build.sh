#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-$PWD/build/PS5 Link.app}"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
xcrun swiftc -O -warnings-as-errors -target arm64-apple-macos12.0 \
  -module-cache-path /tmp/ps5link-swift-cache Sources/App/*.swift Sources/Shared/*.swift \
  -o "$OUT/Contents/MacOS/PS5Link" \
  -framework Cocoa -framework SystemConfiguration
xcrun swiftc -O -warnings-as-errors -target arm64-apple-macos12.0 \
  -module-cache-path /tmp/ps5link-swift-cache Sources/SharingService/NetworkWatch.swift Sources/Shared/AdapterSelection.swift \
  -o "$OUT/Contents/Resources/NetworkWatch" -framework SystemConfiguration
ICON_WORK=$(mktemp -d /tmp/ps5link-icon.XXXXXX)
trap 'rm -rf "$ICON_WORK"' EXIT
xcrun swiftc -O -module-cache-path /tmp/ps5link-swift-cache scripts/Icon.swift -o "$ICON_WORK/render" -framework Cocoa
"$ICON_WORK/render" "$ICON_WORK/AppIcon.iconset"
python3 scripts/package-icon.py "$ICON_WORK/AppIcon.iconset" "$OUT/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -warnings-as-errors -target arm64-apple-macos12.0 \
  -module-cache-path /tmp/ps5link-swift-cache Sources/SharingService/Controller.swift Sources/Shared/Control.swift \
  -o "$OUT/Contents/Resources/Controller" -framework Security -framework SystemConfiguration
codesign --force --sign - --options runtime "$OUT/Contents/Resources/Controller"
codesign --force --sign - --options runtime "$OUT/Contents/Resources/NetworkWatch"
cp Sources/SharingService/install-service.sh Sources/SharingService/helper.sh "$OUT/Contents/Resources/"
rm -f "$OUT/Contents/Resources/Setup Guide.html"
chmod 755 "$OUT/Contents/MacOS/PS5Link" "$OUT/Contents/Resources/helper.sh"
cat > "$OUT/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.ps5link.app</string>
<key>CFBundleName</key><string>PS5 Link</string>
<key>CFBundleDisplayName</key><string>PS5 Link</string>
<key>CFBundleExecutable</key><string>PS5Link</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.8</string>
<key>CFBundleVersion</key><string>12</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
EOF
plutil -lint "$OUT/Contents/Info.plist"
codesign --force --sign - --options runtime "$OUT"
codesign --verify --deep --strict "$OUT"
"$OUT/Contents/MacOS/PS5Link" --self-test
python3 Tests/test-worker-recovery.py
python3 Tests/test-sharing-state.py
bash Tests/test-stop.sh
bash Tests/test-auto-worker.sh
echo "Built: $OUT"

TEST_WORK=$(mktemp -d /tmp/ps5link-selection.XXXXXX)
trap 'rm -rf "$ICON_WORK" "$TEST_WORK"' EXIT
xcrun swiftc -O -warnings-as-errors -target arm64-apple-macos12.0 \
  -module-cache-path /tmp/ps5link-swift-cache Sources/Shared/AdapterSelection.swift Tests/AdapterSelectionTests.swift \
  -o "$TEST_WORK/test" -framework SystemConfiguration
"$TEST_WORK/test"
