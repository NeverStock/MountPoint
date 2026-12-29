#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "$(dirname "$0")"
b="$1"
nt="$b/ntfs-3g-2026.11.30"
cs="$b/MountPoint.app/Contents"
opts=(-mmacosx-version-min=26.0 -O2 -DHAVE_CONFIG_H -I"$nt" -I"$nt/include/ntfs-3g" -ffile-prefix-map="$b"=MountPoint/out)
clang "${opts[@]}" -DMP_JOURNAL -c ../Linux/device.c -o "$b/journal-device.o"
clang "${opts[@]}" -c Probe.c -o "$b/journal-probe.o"
python3 ramdisk.py "$b/guest-build/root" "$cs/Resources/Linux/Repair.cpio.gz"
swiftc -parse-as-library -O -target arm64-apple-macosx26.0 -import-objc-header Host.h Helper.swift "$b"/journal-{device,probe}.o "$nt/libntfs-3g/.libs/libntfs-3g.a" -o "$cs/Helpers/JournalVolume"
codesign --force --sign - --options runtime --timestamp=none --entitlements ../Linux/vm.plist "$cs/Helpers/JournalVolume"
