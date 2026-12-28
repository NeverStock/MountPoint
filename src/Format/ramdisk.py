# SPDX-License-Identifier: GPL-2.0-or-later
# Separate initramfs. Normal mounts never contain or execute the formatter.
from pathlib import Path
import gzip,shutil,subprocess,sys,tempfile
root,output=map(Path,sys.argv[1:])
with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
    dest=Path(tmp)
    for directory in 'bin sbin dev proc sys tmp etc usr/lib lib/modules'.split():
        (dest/directory).mkdir(parents=True,exist_ok=True)
    for name in ('virtio_blk','rng-core','virtio-rng'):
        entry,=(root/'lib/modules').rglob(name+'.ko.gz')
        (dest/'lib/modules'/(name+'.ko')).write_bytes(gzip.decompress(entry.read_bytes()))
    for name in ['sbin/blkid','sbin/mke2fs','sbin/e2fsck','bin/busybox.static']:
        shutil.copy(root/name,dest/name)
    for directory in ('lib','usr/lib'):
        for f in (root/directory).glob('*.so*'):
            if f.name.startswith(('ld-musl','libc.','libext2fs','libcom_err','libblkid','libuuid','libe2p','libss.','libintl','libeconf','libz.')):
                shutil.copy(f,dest/directory/f.name,follow_symlinks=False)
    (dest/'bin/sh').symlink_to('busybox.static')
    (dest/'etc/mtab').symlink_to('/proc/self/mounts')
    shutil.copy(Path(__file__).with_name('init'),dest/'init')
    (dest/'init').chmod(0o755)
    with output.open('wb') as stream:
        subprocess.run(['/bin/bash','-c','set -eo pipefail; export COPYFILE_DISABLE=1; find . | cpio -o -H newc | gzip -2'],cwd=dest,stdout=stream,check=True)
