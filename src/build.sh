#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
umask 022
cd "$(dirname "$0")"
BUILD=${1:?absolute path to a new build directory}
: "${FT_ROOT:?set FT_ROOT to the extracted FUSE-T 1.2.9 directory}"
[[ "$BUILD" == /* && "$FT_ROOT" == /* && ! -e "$BUILD/MountPoint.app" ]]
cs="$BUILD/MountPoint.app/Contents"
mkdir -p "$cs"/{MacOS,Helpers,Frameworks,Resources}
cp "$FT_ROOT/lib/libfuse-t-1.2.9.dylib" "$cs/Frameworks/libfuse-t.dylib"
cp "$FT_ROOT/bin/go-nfsv4-1.2.9" "$cs/Helpers/go-nfsv4"
cp "$FT_ROOT/LICENSE.rtf" "$cs/Resources/FUSE-T-LICENSE.rtf"
for binary in "$cs/Helpers/go-nfsv4" "$cs/Frameworks/libfuse-t.dylib"; do
    codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "6DY7Z4SVDZ"' "$binary"
done
cp vendor/YYJSON-LICENSE "$cs/Resources/yyjson-MIT.txt"
bash frontend.sh "$cs/Helpers/FinderVolume"
bash engine.sh "$BUILD"
cp "$BUILD/BridgeEngine" "$cs/Helpers/"
strip -S -x "$cs/Helpers/BridgeEngine"
codesign --force --sign - --options runtime --timestamp=none "$cs/Helpers/BridgeEngine"
cp "$BUILD/ntfs-3g-2026.11.30/COPYING" "$cs/Resources/GPL-2.txt"
cp "$BUILD/OpenMacFUSE/LICENSE" "$cs/Resources/OpenMacFUSE-MIT.txt"
cp "$BUILD/OpenMacFUSE/NOTICE" "$cs/Resources/NOTICE.txt"
bash Linux/bundle.sh "$BUILD"
bash Format/build.sh "$BUILD"
bash Repair/build.sh "$BUILD"
swift Icon.swift "$BUILD/Bridge.iconset" "$PWD/Icon.png"
iconutil -c icns "$BUILD/Bridge.iconset" -o "$cs/Resources/Bridge.icns"
bash ui.sh "$BUILD"
codesign --verify --deep --strict --verbose=2 "$BUILD/MountPoint.app"
