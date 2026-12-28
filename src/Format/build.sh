#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "$(dirname "$0")"
b="$1"
nt="$b/ntfs-3g-2026.11.30"
cs="$b/MountPoint.app/Contents"
python3 ramdisk.py "$b/guest-build/root" "$cs/Resources/Linux/Format.cpio.gz"
opts=(-mmacosx-version-min=26.0 -O2 -DHAVE_CONFIG_H -I"$nt" -I"$nt/include/ntfs-3g" -ffile-prefix-map="$b"=MountPoint/out)
for f in attrdef boot sd utils mkntfs;do
    clang "${opts[@]}" -Dmain=mp_mkntfs -c "$nt/ntfsprogs/$f.c" -o "$b/format-$f.o"
done
clang "${opts[@]}" -DMP_FORMAT -c ../Linux/device.c -o "$b/format-device.o"
clang "${opts[@]}" -c Format.c -o "$b/format.o"
swiftc -parse-as-library -O -target arm64-apple-macosx26.0 -import-objc-header Format.h Helper.swift "$b/format.o" "$b"/format-{device,attrdef,boot,sd,utils,mkntfs}.o "$nt/libntfs-3g/.libs/libntfs-3g.a" -o "$cs/Helpers/FormatVolume"
codesign --force --sign - --options runtime --timestamp=none --entitlements ../Linux/vm.plist "$cs/Helpers/FormatVolume"
