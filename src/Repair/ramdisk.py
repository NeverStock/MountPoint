# SPDX-License-Identifier: GPL-2.0-or-later
# A separate guest for one journal replay. No shared filesystem or network.
from pathlib import Path
import gzip, shutil, subprocess, sys, tempfile

root, output = map(Path, sys.argv[1:])
with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
    dest = Path(tmp)
    for directory in 'bin dev proc sys tmp mnt etc lib/modules'.split():
        (dest / directory).mkdir(parents=True, exist_ok=True)
    for name in ('virtio_blk', 'rng-core', 'virtio-rng', 'nls_utf8', 'ntfs3',
                 'loop', 'dm-mod', 'dm-bufio', 'dm-snapshot'):
        entry, = (root / 'lib/modules').rglob(name + '.ko.gz')
        (dest / 'lib/modules' / (name + '.ko')).write_bytes(gzip.decompress(entry.read_bytes()))
    subprocess.run([root.parent / 'toolchain/ziglang/zig', 'cc', '-target', 'aarch64-linux-musl',
                    '-static', '-O2', '-Wall', '-s', Path(__file__).with_name('snapshot.c'),
                    '-o', dest / 'bin/snapshot'], check=True)
    shutil.copy(root / 'bin/busybox.static', dest / 'bin/busybox.static')
    for name in 'sh poweroff mount umount insmod grep sync dmesg cat truncate losetup'.split():
        (dest / 'bin' / name).symlink_to('busybox.static')
    (dest / 'etc/mtab').symlink_to('/proc/self/mounts')
    shutil.copy(Path(__file__).with_name('init'), dest / 'init')
    (dest / 'init').chmod(0o755)
    with output.open('wb') as stream:
        subprocess.run(['/bin/bash', '-c',
                        'set -eo pipefail; export COPYFILE_DISABLE=1; find . | cpio -o -H newc | gzip -2'],
                       cwd=dest, stdout=stream, check=True)
