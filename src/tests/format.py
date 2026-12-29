# SPDX-License-Identifier: GPL-2.0-or-later
"""Offline destructive-path tests restricted to brand-new sparse disk images."""
import contextlib, os, plistlib, shutil, signal, subprocess, sys, tempfile
from pathlib import Path

def run(*args):
    return subprocess.check_output(args,stdin=subprocess.DEVNULL)

def info(device):
    return plistlib.loads(run('/usr/sbin/diskutil','info','-plist',device))

def require(condition):
    if not condition:
        raise RuntimeError('Unexpected image identity, geometry or filesystem')

@contextlib.contextmanager
def attached(image):
    result=plistlib.loads(run('/usr/bin/hdiutil','attach','-nomount','-plist','-imagekey',
                             'diskimage-class=CRawDiskImage',image))
    whole,=[e['dev-entry'] for e in result['system-entities']
            if e.get('dev-entry') and info(e['dev-entry']).get('WholeDisk')]
    def check():
        entry=info(whole)
        require(entry.get('VirtualOrPhysical')=='Virtual' and entry.get('BusProtocol')=='Disk Image'
                and entry.get('WholeDisk') and entry.get('Size')==image.stat().st_size)
        images=plistlib.loads(run('/usr/bin/hdiutil','info','-plist'))['images']
        require(any(x.get('image-path')==str(image) and any(e.get('dev-entry')==whole
                    for e in x['system-entities']) for x in images))
    check()
    try:
        yield info(whole)['DeviceIdentifier']
    finally:
        check()
        run('/usr/bin/hdiutil','detach',whole)

def main():
    if len(sys.argv)!=2 or os.getuid()==0:
        raise SystemExit('Usage: python3 src/tests/format.py /path/to/MountPoint.app')
    contents=Path(sys.argv[1]).resolve()/'Contents'
    src=Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory() as directory:
        base=Path(directory).resolve()/'FormatLab.app/Contents'
        base.mkdir(parents=True)
        plist=plistlib.loads((contents/'Info.plist').read_bytes())
        plist.update(CFBundleExecutable='Lab',CFBundleIdentifier='local.mountpoint.format-test')
        (base/'Info.plist').write_bytes(plistlib.dumps(plist))
        exe=base/'MacOS/Lab'
        exe.parent.mkdir()
        (base/'Helpers').mkdir()
        shutil.copy2(contents/'Helpers/FormatVolume',base/'Helpers/FormatVolume')
        (base/'Resources').symlink_to(contents/'Resources',target_is_directory=True)
        subprocess.run(['swiftc','-swift-version','5','-target','arm64-apple-macosx26.0',
            '-D','FORMAT_LAB','-D','BRIDGE_IMAGE_TEST','Inventory.swift','Journal.swift','Language.swift',
            'Partition.swift','Volume.swift','MountRules.swift','Bridge.swift','Panel.swift',
            'tests/FormatLab.swift','-o',exe],check=True,cwd=src)
        for fmt,kind in [('NTFS','ntfs'),('ext4',None),('ExFAT','exfat'),('FAT32','msdos'),('JHFS+','hfs')]:
            image=Path(directory).resolve()/(fmt+'.img')
            with image.open('xb') as f:
                f.truncate(335544320)
            with attached(image) as disk:
                # Do not leave child tools running against a detached disk number.
                with subprocess.Popen([exe,fmt,disk],start_new_session=True) as lab:
                    try:
                        status=lab.wait(timeout=120)
                    except BaseException:
                        with contextlib.suppress(ProcessLookupError):
                            os.killpg(lab.pid,signal.SIGKILL)
                        lab.wait()
                        raise
                    require(status==0)
            with attached(image) as disk:
                part=info(disk+'s1')
                if kind:
                    require(part.get('FilesystemType')==kind and part.get('VolumeName')=='MPTRIAL')
                else:
                    require(part.get('Content')=='Linux Filesystem')
                    with image.open('rb') as f:
                        f.seek(part['PartitionMapPartitionOffset']+1024+56)
                        require(f.read(2)==b'\x53\xef')
            image.unlink()
            print('PASS reattach',fmt,flush=True)

if __name__=='__main__':
    main()
