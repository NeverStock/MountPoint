#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/json.o" "$tmp/test"; rmdir "$tmp"' EXIT
clang -std=gnu11 -DYYJSON_DISABLE_NON_STANDARD=1 -c vendor/yyjson.c -o "$tmp/json.o"
clang++ -std=c++17 -DYYJSON_DISABLE_NON_STANDARD=1 tests/Directory.cpp "$tmp/json.o" -o "$tmp/test"
"$tmp/test"
