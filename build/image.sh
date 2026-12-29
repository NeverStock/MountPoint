#!/bin/bash
set -eu
cd "$(dirname "$0")"
b="$PWD"
: "${MKNTFS:?set MKNTFS to an absolute path to mkntfs}"
[[ -d ../out/MountPoint.app && ! -e Lab.app && ! -e original.img && ! -e lab-source && $EUID -ne 0 ]]
bash ../src/tests/places.sh
cs="$b/Lab.app/Contents"
mkdir -p "$cs"/{Helpers,MacOS,Resources}
cp -R ../src/Localization/*.lproj "$cs/Resources/"
cp ../src/Info.plist "$cs/"
plutil -replace CFBundleIdentifier -string local.mountpoint.image-tests "$cs/Info.plist"
cp ../out/MountPoint.app/Contents/Helpers/BridgeEngine "$cs/Helpers/"
python3 stage.py
clang -Wall -Werror -O2 -fblocks lab-source/PlaceChecks.c -o "$cs/Helpers/Watcher"
bash lab-source/frontend.sh "$cs/Helpers/FinderVolume"
cd ../src
swiftc -swift-version 5 -target arm64-apple-macosx26.0 -D BRIDGE_IMAGE_TEST -O Bridge.swift Panel.swift Language.swift Partition.swift Inventory.swift Journal.swift "$b/lab-source/Volume.swift" MountRules.swift "$b/Harness.swift" -o "$cs/MacOS/MountPoint"
cd "$b"
for id in 1 2; do
 img="$PWD/trial$id.img"
 bash make-case.sh "$img"
 BRIDGE_TEST_ICON=sd "$cs/MacOS/MountPoint" "$img" fast >"run$id.log" 2>&1 || { tail -9 "run$id.log";exit 1; }
 grep -Fqx "PUBLIC $(cat root.txt)/MountPoint" "run$id.log"
 grep -q 'STAGE PASS-native' "run$id.log"
 test ! -e "$(cat root.txt)/MountPoint"
 echo "PASS mount, copy, flush, automatic folder removal and native readback $id"
done
case "$(cat root.txt)" in /private/tmp/MP-Dynamic-*) rmdir "$(cat root.txt)" ;; esac
