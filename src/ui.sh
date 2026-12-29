#!/bin/bash
# Build the controller and the disposable window. Keep the verified drivers intact.
set -euo pipefail
cd "$(dirname "$0")"
[[ "$1" == /* ]]
app="$1/MountPoint.app"
cs="$app/Contents"
ui="$cs/Helpers/MountPointWindow.app"
test -x "$cs/Helpers/BridgeEngine"
test -x "$cs/Helpers/FinderVolume"
mkdir -p "$ui/Contents/"{MacOS,Resources}
mkdir -p "$cs/Library/LaunchDaemons"
install -m 0644 local.mountpoint.sdaccess.v122.plist "$cs/Library/LaunchDaemons/"
cp Info.plist "$cs/"
cp Info.plist "$ui/Contents/"
/usr/bin/plutil -replace CFBundleIdentifier -string local.mountpoint.mac.window "$ui/Contents/Info.plist"
/usr/bin/plutil -replace CFBundleExecutable -string MountPointWindow "$ui/Contents/Info.plist"
/usr/bin/plutil -remove LSMultipleInstancesProhibited "$ui/Contents/Info.plist"
cp -R Localization/*.lproj "$cs/Resources/"
install -m 0644 SourceUpdate.py "$cs/Resources/"
cp -R Localization/*.lproj "$cs/Resources/Bridge.icns" "$ui/Contents/Resources/"
chmod -R a+rX,go-w "$app"
opts=(-swift-version 5 -target arm64-apple-macosx26.0 -O Language.swift Partition.swift Inventory.swift Journal.swift Volume.swift MountRules.swift Bridge.swift Setup.swift Updates.swift DirectUpdate.swift Panel.swift WindowChrome.swift)
swiftc "${opts[@]}" -D BRIDGE_PANEL -o "$ui/Contents/MacOS/MountPointWindow"
codesign --force --sign - --options runtime --timestamp=none "$ui"
swiftc "${opts[@]}" -o "$cs/MacOS/MountPoint"
codesign --force --sign - --options runtime --timestamp=none "$app"
codesign --verify --deep --strict "$app"
