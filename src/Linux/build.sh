#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="$1"
shift
clang -mmacosx-version-min=26.0 -O2 -Wall -I"$FT_ROOT/include/fuse" -D_FILE_OFFSET_BITS=64 -c host.c -o "$out.host.o"
clang -mmacosx-version-min=26.0 -O2 -Wall -c device.c -o "$out.dev.o"
clang -mmacosx-version-min=26.0 -O2 -Wall -fblocks -c ../AccessClient.c -o "$out.access.o"
swiftc -O -target arm64-apple-macosx26.0 -import-objc-header host.h Machine.swift ../Partition.swift "$out.host.o" "$out.dev.o" "$out.access.o" "$FT_ROOT/lib/libfuse-t-1.2.9.a" "$@" -o "$out"
rm "$out.access.o" "$out.host.o" "$out.dev.o"
codesign --force --sign - --options runtime --timestamp=none --entitlements vm.plist "$out"
