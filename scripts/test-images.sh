#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Run only on a disposable test Mac with the supported FSKit module enabled.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${MKNTFS:?absolute path to the mkntfs test tool}"
[[ "$MKNTFS" = /* && -x "$MKNTFS" && $EUID -ne 0 && ! -e out/fixtures ]]
bash src/tests/client.sh
python3 src/tests/fixtures.py "$PWD/out/fixtures" "$PWD/out"
bash build/image.sh
bash build/guest.sh "$PWD/out/fixtures" ext2 ext3 ext4 btrfs xfs zfspart
