#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir="${1:?absolute temp dir}"
mkdir -p "$dir"
flags=(-std=gnu11 -O2 -fblocks -Wall -Werror -mmacosx-version-min=26.0 -framework CoreFoundation -framework DiskArbitration -framework IOKit -framework Security)
clang "${flags[@]}" tests/Policy.c -o "$dir/Policy"
cat > "$dir/Enrolled.h" <<EOF
#define ENROLLED_UID $(id -u)
#define NT_REQUIREMENT "identifier \"local.mountpoint.test\""
#define VM_REQUIREMENT "identifier \"local.mountpoint.test.other\""
#define CLIENT_REQUIREMENT "(" NT_REQUIREMENT ") or (" VM_REQUIREMENT ")"
EOF
clang "${flags[@]}" -I"$dir" tests/PolicyXPC.c -o "$dir/PolicyXPC"
codesign --force --sign - --identifier local.mountpoint.test --options runtime "$dir/PolicyXPC"
"$dir/PolicyXPC"
clang "${flags[@]}" tests/Account.c -o "$dir/Account"
file=$(mktemp "$dir/account.XXXXXXXX")
trap 'rm -f "$file"' EXIT
printf '%s %s\n' "$(id -u)" "$(dsmemberutil getuuid -u "$(id -u)" | tr '[:lower:]' '[:upper:]')" > "$file"
"$dir/Account" "$file"
