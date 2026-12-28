#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
fixture="${1:?pass directory of private unpartitioned test files}"
shift
test "$#" -gt 0
base="$(mktemp -d "$PWD/out/guest.XXXXXXXX")"
cs="$base/GuestTests.app/Contents"
mkdir -p "$cs"/{Helpers,MacOS,Resources}
cp -cR out/MountPoint.app/Contents/{Frameworks,Resources} "$cs/"
cp -c out/MountPoint.app/Contents/Helpers/{LinuxVolume,go-nfsv4} "$cs/Helpers/"
cp src/Info.plist "$cs/Info.plist"
plutil -replace CFBundleIdentifier -string local.mountpoint.guest-tests "$cs/Info.plist"
swiftc -swift-version 5 -target arm64-apple-macosx26.0 -O -D BRIDGE_GUEST_TEST -D BRIDGE_IMAGE_TEST src/{Bridge,Panel,Language,Partition,Inventory,Volume,MountRules}.swift build/GuestHarness.swift -o "$cs/MacOS/MountPoint"
for kind in "$@";do
    type=0FC63DAF-8483-4772-8E79-3D69D8477DE4
    case "$kind" in
        ext2|ext3|ext4) name=$kind ;;
        xfs) name=XFS ;;
        btrfs) name=Btrfs ;;
        zfspart) name=ZFS;type=6A898CC3-1DD2-11B2-99A6-080020736631 ;;
        *) exit 2 ;;
    esac
    python3 src/tests/gpt.py "$fixture/$kind.img" "$base/$kind.img" "$type"
    "$cs/MacOS/MountPoint" "$base/$kind.img" "$name"
    rm "$base/$kind.img"
done
