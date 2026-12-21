#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="$PWD"
build="$1"
mkdir -p "$build"
cd "$build"
nt="$PWD/ntfs-3g-2026.11.30"
om="$PWD/OpenMacFUSE"
config=$(cd "$base"; shasum -a 256 prepare.py energy.patch idle.patch vendor/SHA256)
if [ -f configured ] && [ "$(cat configured)" != "$config" ]; then
  echo 'Build inputs changed. Use an empty build directory.' >&2
  exit 1
fi
if [ ! -f configured ]; then
  (cd "$base/vendor"; shasum -a 256 -c SHA256)
  tar -xzf "$base/vendor/ntfs-3g_ntfsprogs-2026.11.30.tgz"
  tar -xzf "$base/vendor/OpenMacFUSE.tar.gz"
  python3 "$base/prepare.py" "$nt" "$om"
  (cd "$nt"; PKG_CONFIG=/usr/bin/true ./configure --disable-ntfs-3g --disable-ntfsprogs --disable-shared --enable-static --without-uuid --without-hd --disable-mount-helper --disable-nfconv --disable-plugins CC=clang CFLAGS="-O2 -mmacosx-version-min=26.0")
  printf "%s\n" "$config" > configured
fi
make -j8 -C "$nt/libntfs-3g"
make -j8 -C "$om" lib MINVER=26.0
clang -ffile-prefix-map="$base"=MountPoint/src -ffile-prefix-map="$build"=MountPoint/out -fblocks -std=gnu11 -O2 -Wall -Wno-deprecated-declarations -mmacosx-version-min=26.0 -DHAVE_CONFIG_H -DFUSE_USE_VERSION=26 -I"$nt" -I"$nt/include/ntfs-3g" -I"$om/include" -I"$om/src" \
    "$base/bridge.c" "$base/AccessClient.c" "$nt/src/ntfs-3g.c" "$nt/src/ntfs-3g_common.c" "$nt/libntfs-3g/.libs/libntfs-3g.a" "$om/build/libopenmacfuse.a" -framework CoreFoundation -framework DiskArbitration -framework IOKit -o BridgeEngine
