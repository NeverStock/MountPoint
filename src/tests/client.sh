#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/json.o" "$tmp/local"; rmdir "$tmp"' EXIT
clang -std=gnu11 -DYYJSON_DISABLE_NON_STANDARD=1 -c vendor/yyjson.c -o "$tmp/json.o"
clang++ -std=c++17 -DYYJSON_DISABLE_NON_STANDARD=1 tests/Client.cpp "$tmp/json.o" -o "$tmp/local"
testfile=$PWD/tests/client.py
(cd "$tmp" && python3 "$testfile")
