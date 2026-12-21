#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="$1"
cs="$build/MountPoint.app/Contents"
out="$cs/Resources/Linux"
mkdir -p "$out"
if [ ! -e "$build/guest-build/Guest.cpio.gz" ]; then bash prepare.sh "$build/guest-build"; fi
cp "$build/guest-build/"{LinuxKernel,Guest.cpio.gz} packages.json "$out/"
bash build.sh "$cs/Helpers/LinuxVolume"
