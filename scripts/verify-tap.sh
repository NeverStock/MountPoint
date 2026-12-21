#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Compare a tap against the public release and an independent checkout of its tag.
set -euo pipefail
[[ $# == 3 ]] || { echo 'Usage: bash scripts/verify-tap.sh OWNER TAP TAG_CHECKOUT' >&2; exit 64; }
owner=$1
tap=$2
source=$3
[[ "$owner" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]]
version=$(plutil -extract CFBundleShortVersionString raw "$source/src/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
test "$(git -C "$source" rev-parse HEAD)" = "$(git -C "$source" rev-parse "refs/tags/v$version^{commit}")"
name="MountPoint-$version-source.zip"
url="https://github.com/$owner/MountPoint/releases/download/v$version"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for file in "$name" SHA256SUMS; do
  curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 --max-time 120 "$url/$file" -o "$tmp/$file"
done
# Compare the one expected line without following paths from a remote manifest.
(cd "$tmp" && shasum -a 256 "$name" | cmp - SHA256SUMS)
python3 "$(dirname "$0")/make-tap.py" "$tmp/expected" --owner "$owner" \
  --archive "$tmp/$name" --source-dir "$source"
diff -rq -x .git "$tmp/expected" "$tap"
ruby -c "$tap/Formula/mountpoint.rb"
echo "Verified release v$version, source files, formula and dependencies."
