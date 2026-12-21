#!/bin/bash
set -eu
: "${MKNTFS:?set MKNTFS to an absolute path to mkntfs}"
[[ "$MKNTFS" == /* && -x "$MKNTFS" ]]
[[ ! -e raw.img && ! -L raw.img && ! -L original.img ]]
cd "$(dirname "$0")"
test ! -e /Volumes/MPTrial
test ! -e "/Volumes/MPTrial NTFS"
test ! -e "$1"
if [ ! -f original.img ];then
 mkfile -n 80m raw.img
 "$MKNTFS" -F -Q -L MPTrial -s 512 raw.img >format.log 2>&1
 python3 ../src/tests/gpt.py raw.img original.img
 rm raw.img
fi
cp -c original.img "$1" || cp original.img "$1"
