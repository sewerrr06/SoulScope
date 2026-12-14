#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="$HOME/Applications/SoulScope.app"
mkdir -p "$app/Contents/MacOS"
swiftc App.swift Panel.swift Link.swift BLE.swift -o "$app/Contents/MacOS/SoulScope"
cat > "$app/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SoulScope</string>
<key>CFBundleIdentifier</key><string>local.soulscope.monitor</string>
<key>CFBundleName</key><string>SoulScope</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Читання показників Kia через ELM327</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
