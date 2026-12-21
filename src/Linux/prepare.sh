#!/bin/bash
# Build in a private directory, without installing frameworks, drivers or tools.
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
cd "$1"
mkdir -p toolchain
wheel=ziglang-0.13.0-py3-none-macosx_12_0_arm64.whl
if [[ ! -f "toolchain/$wheel" ]]; then
  [[ ${MP_OFFLINE:-0} != 1 ]] || { echo "Missing cached Zig wheel" >&2; exit 1; }
  python3 -m pip download --no-deps --only-binary :all: ziglang==0.13.0 -d toolchain
fi
echo "5408ad3a6cb342fb4e4e2351a3725adfcae82eaadebe85fdbbdad9c0ac8b1e24  toolchain/$wheel" | shasum -a 256 -c -
unzip -qo "toolchain/$wheel" -d toolchain
chmod +x toolchain/ziglang/zig
toolchain/ziglang/zig cc -target aarch64-linux-musl -static -O2 -Wall -s "$src/guest.c" -o fileserver
python3 "$src/fetch.py"
python3 "$src/makeguest.py"
