# SPDX-License-Identifier: GPL-2.0-or-later
"""Create a disposable NTFS 3.1 volume with a pending v1.1 log checkpoint.

Both restart pages indicate an unclean shutdown. No user transactions are
pending, so this tests journal recognition and clean dismount, not undo/redo
of a specific file operation. Never accept an existing image or a device.
"""
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

PAGE = 4096
LENGTH = 96 << 20


def protect(page, offset, sequence):
    """Apply NTFS sector fixups to a freshly constructed 4 KiB page."""
    struct.pack_into('<HH', page, 4, offset, 9)
    struct.pack_into('<H', page, offset, sequence)
    for sector in range(1, 9):
        end = 512 * sector
        page[offset + sector * 2:offset + sector * 2 + 2] = page[end - 2:end]
        struct.pack_into('<H', page, end - 2, sequence)
    return page


def journal(size):
    # The first two pages hold restart areas, the next two are tail copies.
    bits = 67 - size.bit_length()
    lsn = (1 << (64 - bits)) | ((4 * PAGE + 64) >> 3)
    restart = bytearray(PAGE)
    struct.pack_into('<4s12xIIHHH', restart, 0, b'RSTR', PAGE, PAGE, 48, 1, 1)
    struct.pack_into('<QHHHHIHHQIHHI', restart, 48,
                     lsn, 1, 0xffff, 0, 0, bits, 224, 64, size, 64, 48, 64, 1)
    struct.pack_into('<QQHH8xI8s', restart, 48 + 64, lsn, lsn,
                     0xffff, 0xffff, 8, 'NTFS'.encode('utf-16le'))
    record = bytearray(PAGE)
    struct.pack_into('<4s4xQIHHH6xQ', record, 0, b'RCRD', lsn, 1, 1, 1,
                     64 + 48 + 64, lsn)
    struct.pack_into('<Q16xI4xI', record, 64, lsn, 64, 2)
    struct.pack_into('<IIQ', record, 64 + 48, 1, 0, lsn)
    return {0: protect(restart.copy(), 30, 1),
            PAGE: protect(restart.copy(), 30, 2),
            4 * PAGE: protect(record, 40, 3)}


def locate_log(stream):
    boot = stream.read(512)
    if boot[3:11] != b'NTFS    ' or boot[11:14] != b'\x00\x02\x08' or boot[64] != 246:
        raise ValueError('Unexpected NTFS geometry')
    # mkntfs creates a contiguous unnamed DATA stream in MFT record 2.
    stream.seek(struct.unpack_from('<Q', boot, 48)[0] * PAGE + 2 * 1024)
    mft = stream.read(1024)
    if mft[:4] != b'FILE' or '$LogFile'.encode('utf-16le') not in mft:
        raise ValueError('Unexpected MFT layout')
    offset = struct.unpack_from('<H', mft, 20)[0]
    while offset < 510:
        kind, length = struct.unpack_from('<II', mft, offset)
        if length < 24 or offset + length > 510:
            break
        if kind == 128 and mft[offset + 8:offset + 10] == b'\x01\x00':
            size = struct.unpack_from('<Q', mft, offset + 48)[0]
            run = offset + struct.unpack_from('<H', mft, offset + 32)[0]
            n, k = mft[run] & 15, mft[run] >> 4
            count = int.from_bytes(mft[run + 1:run + 1 + n], 'little')
            lcn = int.from_bytes(mft[run + 1 + n:run + 1 + n + k], 'little')
            if count * PAGE == size and count >= 50 and 0 < lcn <= (LENGTH - size) // PAGE:
                return lcn * PAGE, size
        offset += length
    raise ValueError('Expected single contiguous $LogFile extent')


def create_fixture(mkntfs, image):
    image = Path(image).absolute()
    if not os.getuid() or os.path.lexists(image):
        raise ValueError('Run unprivileged and specify a new image path')
    # Keep the format target private and fixed. Link the completed image into
    # place only if the requested output path is still unused.
    with tempfile.TemporaryDirectory(dir=image.parent) as tmp:
        path = Path(tmp) / 'fixture.img'
        with path.open('x+b') as stream:
            stream.truncate(LENGTH)
            subprocess.run([Path(mkntfs).resolve(strict=True), '-Q', '-F', '-T',
                            '-s', '512', '-c', str(PAGE), '-p', '2048', '-H', '255',
                            '-S', '63', '-L', 'MPTEST', path.name],
                           cwd=tmp, stdin=subprocess.DEVNULL, check=True)
            start, size = locate_log(stream)
            for offset, page in journal(size).items():
                stream.seek(start + offset)
                if stream.read(PAGE) != b'\xff' * PAGE:
                    raise ValueError('Expected an empty log')
                stream.seek(start + offset)
                stream.write(page)
        os.link(path, image)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('Usage: python3 ntfs_replay_fixture.py /path/to/mkntfs new.img')
    create_fixture(*sys.argv[1:])
