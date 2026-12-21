"""Generate disposable filesystem fixtures only inside a new test directory."""
from pathlib import Path
import sys,struct,subprocess,shutil
out=Path(sys.argv[1]).resolve()
linux=Path(__file__).resolve().parents[1]/'Linux'
build=Path(sys.argv[2]).resolve()/'guest-build'
out.mkdir(parents=True,exist_ok=False)
for name in ['root','fileserver']:
    (out/name).symlink_to(build/name)
def run(*args):
    subprocess.run(args,cwd=out,check=True)
run(sys.executable,linux/'makeguest.py','--test')
run('swiftc',linux.parent/'tests/FixtureMachine.swift','-o','lab')
run('codesign','-s','-','--force','--entitlements',linux/'vm.plist','lab')
for typ in ['ext2','ext3','ext4','btrfs','xfs','zfs']:
    name=typ+'.img'
    with (out/name).open('xb') as f:f.truncate(512*1024*1024)
    p=subprocess.run(['./lab',name,'mp_fixture','fixture='+typ],cwd=out,stdout=subprocess.PIPE,timeout=60,check=True)
    if b'FIXTURE_READY' not in p.stdout:raise RuntimeError(p.stdout)
with (out/'zfs.img').open('rb') as src, (out/'zfspart.img').open('xb') as dst:
    src.seek(1056)
    start,end=struct.unpack('<QQ',src.read(16))
    if not 0<start<end<1048576:raise ValueError('Invalid test GPT')
    src.seek(start*512)
    remaining=(end-start+1)*512
    while remaining:
        b=src.read(min(1048576,remaining))
        if not b:raise EOFError()
        if b.strip(b'\0'):dst.write(b)
        else:dst.seek(len(b),1)
        remaining-=len(b)
    dst.truncate()
