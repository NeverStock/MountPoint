#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# No sudo, system installation, plug-in registration or disk mounts.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 022
[[ $EUID -ne 0 && $(uname -m) == arm64 && $(sw_vers -productVersion|cut -d. -f1) -ge 26 ]] ||
    { echo 'Use an Apple silicon Mac running macOS 26+ as a standard user.' >&2; exit 1; }
# Autotools in the upstream NTFS release cannot handle whitespace.
[[ ! "$PWD" =~ [[:space:]] ]] || { echo 'Use a source path without spaces.' >&2; exit 1; }
build="$PWD/out"
[[ ! -e "$build" && ! -L "$build" ]] || { echo 'Use a clean checkout without out/.' >&2; exit 1; }
for tool in swiftc clang python3 make codesign pkgutil pkgbuild productbuild;do command -v "$tool" >/dev/null;done
mkdir "$build"
# Both the in-app updater and Homebrew can provide pre-verified resources.
# Copy them to the standard layout, verify digests again and never fetch
# missing dependencies from within the build sandbox.
case "${1:-}" in
  --offline|--homebrew)
    [[ $# = 2 && "$2" = /* && -d "$2" ]]
    export MP_OFFLINE=1 MODE=local
    export FUSE_T_PKG="$2/fuse-t.pkg"
    wheel=ziglang-0.13.0-py3-none-macosx_12_0_arm64.whl
    cache="$build/guest-build"
    mkdir -p "$cache/toolchain" "$cache/apks"
    cp -c "$2/$wheel" "$cache/toolchain/"
    cp -c "$2"/*.apk "$cache/apks/"
    ;;
  '') [[ $# = 0 ]];;
  *) echo 'Usage: bash scripts/build.sh [--offline|--homebrew CACHED_RESOURCES]' >&2; exit 64;;
esac
pkg=${FUSE_T_PKG:-"$build/fuse-t.pkg"}
if [[ -z ${FUSE_T_PKG:-} ]];then
    curl --proto '=https' --proto-redir '=https' --fail --location --retry 3 --max-time 240 -sS \
      'https://github.com/macos-fuse-t/fuse-t/releases/download/1.2.9/fuse-t-macos-installer-1.2.9.pkg' -o "$pkg"
fi
[[ $(shasum -a 256 "$pkg" | cut -d' ' -f1) == a1b893740ded8ea034f1acc522ded1144f4a567a1f416daef8c1441cf2662f7f ]]
pkgutil --check-signature "$pkg"
pkgutil --expand-full "$pkg" "$build/upstream"
export FT_ROOT="$build/upstream/fuse-t-core.pkg/Payload/Library/Application Support/fuse-t"
export FT_APP="$build/upstream/fuse-t-fskit.pkg/Payload/Applications/fuse-t.app"
bash src/build.sh "$build"
bash src/tests/directory.sh
swiftc -swift-version 5 -D UPDATE_TEST src/Updates.swift src/DirectUpdate.swift src/tests/UpdatesTest.swift -o "$build/check-updates"
"$build/check-updates"
/usr/bin/python3 -I -B -S src/tests/source_update.py
# The normal checkout also exercises AppKit and cross-process policy.
# Homebrew builds run without a GUI and without privileged operations.
if [[ $# == 0 ]]; then
    bash src/tests/places.sh
    bash src/tests/policy.sh "$build/policy"
    bash src/tests/languages.sh "$build"
fi
bash src/package.sh "$build"
mkdir "$build/artifacts"
cp "$(cat "$build/installer-directory")"/*.pkg "$build/artifacts/"
(cd "$build/artifacts";shasum -a 256 *.pkg > SHA256SUMS)
echo "Built and tested in $build/artifacts"
