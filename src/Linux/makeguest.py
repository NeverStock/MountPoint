# SPDX-License-Identifier: GPL-2.0-or-later
from pathlib import Path
import gzip,os,sys,zlib,shutil,struct,subprocess
base=Path(__file__).resolve().parent
d=Path('root')
out=Path('guest')
if out.exists():raise SystemExit('Use a fresh guest build directory')
for directory in 'bin sbin opt dev proc sys mnt tmp run etc usr/sbin usr/lib lib lib/modules'.split():
    (out/directory).mkdir(parents=True,exist_ok=True)
image=(d/'boot/vmlinuz-virt').read_bytes()
offset=struct.unpack_from('<I',image,8)[0]
kernel=zlib.decompress(image[offset:],31)
assert kernel[56:60]==b'ARM\x64'
Path('LinuxKernel').write_bytes(kernel)
test='--test' in sys.argv
mods=next((d/'lib/modules').glob('*/modules.dep')).parent
entries={x.split(':')[0]:x.split(':')[1].split() for x in (mods/'modules.dep').read_text().splitlines()}
for m in ['virtio_blk','virtio-rng','vmw_vsock_virtio_transport','ext4','xfs','btrfs']:
    module=next(s for s in entries if s.endswith('/'+m+'.ko.gz'))
    for f in [module]+entries[module]:
        (out/'lib/modules'/Path(f).stem).write_bytes(gzip.decompress((mods/f).read_bytes()))
for f in (mods/'extra').glob('*.ko.gz'):
    shutil.copyfile(f,out/'lib/modules'/f.name)
keep=['bin/busybox.static','sbin/blkid','usr/sbin/zfs','usr/sbin/zpool','sbin/mount.zfs']
if test:keep+=['sbin/mke2fs','sbin/mkfs.xfs','sbin/mkfs.btrfs','sbin/e2fsck','sbin/btrfs','sbin/xfs_repair']
for directory in ['lib','usr/lib']:
    for f in (d/directory).glob('*.so*'):keep.append(str(f.relative_to(d)))
for f in keep:
    shutil.copyfile(d/f,out/f,follow_symlinks=False)
    if not (out/f).is_symlink():(out/f).chmod(0o755)
(out/'bin/sh').symlink_to('busybox.static')
(out/'etc/mtab').symlink_to('/proc/self/mounts')
(out/'etc/passwd').write_text('root:x:0:0:root:/:/bin/sh\n')
(out/'etc/group').write_text('root:x:0:\n')
init=(base/'init').read_text()
if test:init=init.replace('# TEST_ONLY',(base/'tests.init').read_text())
(out/'init').write_text(init)
(out/'init').chmod(0o755)
shutil.copy('fileserver',out/'bin')
with open('Guest.cpio.gz','wb') as gz:
    proc=subprocess.Popen(['bash','-c','set -eo pipefail; export COPYFILE_DISABLE=1; find . | cpio -o -H newc | gzip -2'],cwd=out,stdout=gz)
    if proc.wait()!=0:raise SystemExit(1)
