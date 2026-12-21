#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=$1
tmp=$(mktemp -d)
trap 'rm -f "$tmp/json.o"; rmdir "$tmp"' EXIT
opts=(-mmacosx-version-min=26.0 -arch arm64 -O2 -fvisibility=hidden -DYYJSON_DISABLE_NON_STANDARD=1)
clang "${opts[@]}" -std=gnu11 -c vendor/yyjson.c -o "$tmp/json.o"
clang++ "${opts[@]}" -std=c++17 -Wall -Wextra -Wno-unused-parameter -Wl,-dead_strip FinderVolume.cpp "$tmp/json.o" -o "$out"
codesign --force --sign - --options runtime --timestamp=none "$out"
