#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
tmp=$(mktemp -d /private/tmp/MP-Dynamic-XXXXXXXX)
trap 'rm -f "$tmp/Places.h" "$tmp/check"; rmdir "$tmp"' EXIT
sed "s|^#define MP_PARENT .*|#define MP_PARENT \"$tmp\"|" Places.h > "$tmp/Places.h"
clang -O2 -Wall -Werror -fblocks -I"$tmp" tests/PlaceChecks.c -o "$tmp/check"
"$tmp/check"
