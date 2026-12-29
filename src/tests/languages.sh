#!/bin/bash
# Compile the real interface with an isolated, offline preview entry point.
set -euo pipefail
cd "$(dirname "$0")/.."
build="${1:?pass the absolute directory containing the built application}"
[[ "$build" == /* ]]
preview="$(mktemp -d "$build/languages.XXXXXXXX")"
app="$preview/LanguageTest.app/Contents"
mkdir -p "$app/MacOS" "$preview/previews"
cp -cR "$build/MountPoint.app/Contents/Resources" "$app/"
cp Info.plist "$app/"
plutil -replace CFBundleIdentifier -string "local.mountpoint.preview-$(uuidgen)" "$app/Info.plist"
swiftc -swift-version 5 -target arm64-apple-macosx26.0 -D BRIDGE_UI_TEST Language.swift Partition.swift Inventory.swift Journal.swift Volume.swift MountRules.swift Bridge.swift Setup.swift Updates.swift DirectUpdate.swift Panel.swift WindowChrome.swift tests/LanguageTests.swift -o "$app/MacOS/MountPoint"
echo "$preview/previews"
"$app/MacOS/MountPoint" "$preview/previews"
