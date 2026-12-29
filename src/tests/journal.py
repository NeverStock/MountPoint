# SPDX-License-Identifier: GPL-2.0-or-later
"""Offline VZ tests for the journal helper. Requires a completed build directory.

python3 src/tests/journal.py BUILD_DIR /path/to/mkntfs [/path/to/ntfscp]

Only fresh, private regular files are used. No disk attachment or admin access.
The synthetic checkpoint has no pending user data transactions.
"""
import argparse
import hashlib
import os
import struct
import subprocess
import tempfile
from pathlib import Path

from ntfs_replay_fixture import LENGTH, PAGE, create_fixture, journal, locate_log


def require(test, message):
    if not test:
        raise RuntimeError(message)


def helper(build, temp):
    src = Path(__file__).resolve().parents[1]
    binary = temp / 'Helpers/JournalTest'
    binary.parent.mkdir()
    (temp / 'Resources').symlink_to(build / 'MountPoint.app/Contents/Resources')
    subprocess.run(['swiftc', '-parse-as-library', '-D', 'JOURNAL_IMAGE_TEST',
                    '-target', 'arm64-apple-macosx26.0', '-import-objc-header', src / 'Repair/Host.h',
                    src / 'Repair/Helper.swift', build / 'journal-device.o', build / 'journal-probe.o',
                    build / 'ntfs-3g-2026.11.30/libntfs-3g/.libs/libntfs-3g.a', '-o', binary],
                   check=True)
    subprocess.run(['codesign', '-f', '-s', '-', '--options', 'runtime', '--timestamp=none',
                    '--entitlements', src / 'Linux/vm.plist', binary], check=True)
    return binary


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b''):
            result.update(chunk)
    return result.digest()


def run(binary, path, token, expected, *, writable=False):
    require(path.is_file() and not path.is_symlink() and path.stat().st_size == LENGTH,
            'Unexpected test image')
    before = digest(path)
    result = subprocess.run([binary, path, str(token)], stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, timeout=150)
    require((digest(path) != before) == writable, 'Unexpected change or missing replay')
    require(result.returncode == expected, f'Got {result.returncode}, expected {expected}')
    return result.stdout.strip()


def dirty_volume(stream):
    # Set the flag in the primary and mirrored $Volume records, so rejection
    # cannot be explained by a disagreement between the two MFT copies.
    boot = stream.read(512)
    for cluster in struct.unpack_from('<QQ', boot, 48):
        start = cluster * PAGE + 3 * 1024
        stream.seek(start)
        record = stream.read(1024)
        require(record[:4] == b'FILE', 'Unexpected $Volume record')
        offset = struct.unpack_from('<H', record, 20)[0]
        while offset + 24 < 510:
            kind, length = struct.unpack_from('<II', record, offset)
            require(24 <= length <= 510 - offset, 'Unexpected volume attribute')
            if kind == 0x70 and not record[offset + 8]:
                value = offset + struct.unpack_from('<H', record, offset + 20)[0]
                require(record[value + 8:value + 12] == b'\x03\x01\0\0', 'Expected NTFS 3.1')
                stream.seek(start + value + 10)
                stream.write(b'\x01')
                break
            offset += length
        else:
            raise ValueError('Missing volume information')


def exercise(binary, source, work, ntfscp):
    initial = digest(source)
    token = int(run(binary, source, 0, 0))
    require(0 < token < 2**64, 'Invalid preview token')
    print('PASS read-only RAM preview, original bytes unchanged')
    with source.open('rb') as stream:
        start, _ = locate_log(stream)

    def clone():
        if work.exists():
            work.unlink()
        subprocess.run(['/bin/cp', '-c', source, work], check=True)

    clone()
    run(binary, work, 1 if token != 1 else 2, 65)
    print('PASS wrong token rejected')
    for name, offset, replacement in [
            ('boot copy mismatch', LENGTH - 512 + 72, None),
            ('torn second restart page', start + PAGE + 510, None),
            ('mixed journal versions', start + PAGE + 26, struct.pack('<HH', 0, 2)),
            ('dirty volume', None, None)]:
        clone()
        with work.open('r+b') as stream:
            if offset is None:
                dirty_volume(stream)
            else:
                stream.seek(offset)
                if replacement is None:
                    replacement = bytes([stream.read(1)[0] ^ 1])
                    stream.seek(offset)
                stream.write(replacement)
        run(binary, work, 0, 65)
        run(binary, work, token, 65)
        print('PASS rejected', name)

    clone()
    run(binary, work, token, 0, writable=True)
    run(binary, work, 0, 10)
    run(binary, work, token, 65)
    print('PASS replay on clone, clean status and no second replay')
    if ntfscp:
        # Add an active hibernation signature to the newly clean clone before
        # installing another synthetic checkpoint.
        (work.parent / 'header').write_bytes(b'HIBR' + bytes(PAGE - 4))
        subprocess.run([ntfscp, work.name, 'header', '/hiberfil.sys'], cwd=work.parent,
                       stdin=subprocess.DEVNULL, check=True)
        run(binary, work, 0, 65)
        with work.open('r+b') as stream:
            start, size = locate_log(stream)
            for index, page in journal(size).items():
                stream.seek(start + index)
                stream.write(page)
        run(binary, work, 0, 65)
        run(binary, work, token, 65)
        print('PASS active hibernation rejected on clean and pending journals')
    else:
        print('SKIP hibernation (pass ntfscp to include it)')
    require(digest(source) == initial, 'Source image changed')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build', type=Path)
    parser.add_argument('mkntfs', type=Path)
    parser.add_argument('ntfscp', nargs='?', type=Path)
    args = parser.parse_args()
    require(os.getuid() != 0 and os.getuid() == os.geteuid(), 'Run unprivileged')
    with tempfile.TemporaryDirectory() as directory:
        temp = Path(directory).resolve()
        binary = helper(args.build.resolve(strict=True), temp)
        source = temp / 'source.img'
        create_fixture(args.mkntfs, source)
        exercise(binary, source, temp / 'work.img', args.ntfscp and args.ntfscp.resolve(strict=True))


if __name__ == '__main__':
    main()
