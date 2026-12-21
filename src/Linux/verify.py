# Isolated lab only. The fixture executable only accepts raw files here.
import tempfile,hashlib,os,subprocess,time,sys,uuid
from pathlib import Path
def mounted(p):
    return f' on {p} (fuse-t, ' in subprocess.check_output(['/sbin/mount'],text=True)
for typ in sys.argv[1:] or ['ext2','ext3','ext4','btrfs','xfs','zfspart']:
    src=Path(typ+'.img')
    assert src.is_file() and not src.is_symlink()
    expected={'zfspart':'ZFS','xfs':'XFS','btrfs':'Btrfs'}.get(typ,typ)
    base=Path(tempfile.mkdtemp(dir='/private/tmp',prefix='MP-FSKit-'))
    os.environ.update(MP_FTK_DIR=str(base),FUSE_NFSSRV_PATH=str(Path.cwd()/'go-nfsv4'))
    mp=base/('MPLab '+expected)
    test=mp/('Проверка '+uuid.uuid4().hex)
    payload=os.urandom(3145789)
    for mode in ['rw','ro','rw-clean']:
        if mode=='ro':digest=hashlib.sha256(src.read_bytes()).digest()
        assert not mp.exists()
        child=subprocess.Popen(['./Fixture',str(src),'0','0','ro' if mode=='ro' else 'rw'],stdout=subprocess.PIPE)
        try:
            line=child.stdout.readline().decode().strip()
            assert line==expected,(typ,line)
            for i in range(120):
                if mounted(mp):break
                assert child.poll() is None
                time.sleep(.1)
            assert mounted(mp)
            final=test/'Данные 🎵.bin'
            if mode=='rw':
                test.mkdir()
                x=test/'ABC.txt'
                with open(x,'xb') as f:
                    f.write(payload)
                    f.flush();os.fsync(f.fileno())
                x.rename(final)
                assert final.read_bytes()==payload and final.name in os.listdir(test)
                empty=test/'Empty'
                empty.touch();empty.unlink()
                os.utime(final,(1761234567,1761234567))
                assert int(final.stat().st_mtime)==1761234567
            elif mode=='ro':
                assert final.read_bytes()==payload
                try:(test/'forbidden').write_bytes(b'xx')
                except OSError:pass
                else:raise RuntimeError('read only failed')
            else:
                assert final.read_bytes()==payload
                final.unlink();test.rmdir();assert not test.exists()
        finally:
            # Spotlight may still be finishing a request after the last close.
            # Only retry a normal unmount while our fixture process is alive.
            for attempt in range(24):
                if not mounted(mp) or child.poll() is not None:break
                result=subprocess.run(['/sbin/umount',mp],stderr=subprocess.PIPE)
                if not result.returncode:break
                time.sleep(0.4)
            else:raise RuntimeError(result.stderr)
            code=child.wait(timeout=25)
            print(typ,mode,'exit',code,flush=True)
        assert code==0 and not mounted(mp)
        if mp.exists():mp.rmdir()
        if mode=='ro':assert digest==hashlib.sha256(src.read_bytes()).digest()
    base.rmdir()
print('ALL_OK')
