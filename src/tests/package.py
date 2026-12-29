#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Inspect both flat packages. Exercise scripts as an ordinary user in a private tree."""
import gzip,hashlib,os,plistlib,re,shutil,subprocess as sp,sys,tempfile
from pathlib import Path as P
import xml.etree.ElementTree as ET
if os.getuid()==0 or not __debug__:raise SystemExit('Run with assertions as a normal user')
def run(*a):
    return sp.check_output(list(map(str,a)))
def verify(p,rule=None):
    run('codesign','--verify','--deep','--strict',*(['-R='+rule] if rule else []),p)
def cdh(p):
    info=sp.check_output(['codesign','-dv','--verbose=4',str(p)],stderr=sp.STDOUT)
    return re.search(b'^CDHash=([0-9a-f]+)',info,re.M)[1]
def privacy(root):
    avoid=[str(P.home()).encode()+b'/',str(P.cwd()).encode(),b'/private/var/folders/']
    for p in root.rglob('*'):
        if not p.is_file():continue
        data=p.read_bytes()
        if p.name in ('Guest.cpio.gz','Format.cpio.gz','Repair.cpio.gz'):data=gzip.decompress(data)
        assert not any(x in data for x in avoid),p
def extract(pkg,root,expected):
    run('pkgutil','--expand-full',pkg,root)
    # Installer needs Disk Arbitration, which the Homebrew sandbox denies.
    # Validate the actual embedded choice declarations in both build modes.
    spec=ET.parse(root/'Distribution')
    assert [n.get('choice') for n in spec.findall('choices-outline/line')]==list(expected)
    assert [n.get('id') for n in spec.findall('choice')]==list(expected)
    for node in spec.findall('choice'):
        key=node.get('id')
        ref=node.find('pkg-ref').get('id')
        assert ET.parse(root/(key+'.pkg/PackageInfo')).getroot().get('identifier')==ref
        assert any(n.get('id')==ref and n.text=='#'+key+'.pkg' for n in spec.findall('pkg-ref'))
        if key=='module':
            assert node.get('selected')=="!system.files.fileExistsAtPath('/Applications/fuse-t.app')"
        else:
            assert node.get('start_selected')=='true' and node.get('selected') is None
    if os.environ.get('MP_OFFLINE')!='1':
        choice=plistlib.loads(run('/usr/sbin/installer','-showChoicesXML','-pkg',pkg,'-target','/'))
        actual={c['choiceIdentifier']:bool(c['choiceIsSelected']) for c in choice[0]['childItems']}
        assert actual==expected,actual
def lifecycle(work,src,remove):
    # Only here, in memory, remap absolute paths and emulate root ownership,
    # process visibility and service registration. Never invoke installer scripts as root.
    home=work/'virtual'
    home.mkdir()
    for d in ('Library','Applications','Volumes'):
        (home/d).mkdir(mode=0o755)
        (home/d).chmod(0o755)
    account=home/'Library/PrivilegedHelperTools/local.mountpoint.sdaccess.account'
    job=account.with_suffix('')
    app=home/'Applications/MountPoint.app'
    ft=home/'Applications/fuse-t.app'
    pre=src/'main.pkg/Scripts/preinstall'
    post=src/'main.pkg/Scripts/postinstall'
    module=src/'module.pkg/Scripts/preinstall'
    uid=os.getuid()
    gid=home.stat().st_gid
    assert re.fullmatch('[a-zA-Z0-9/_-]+',str(home))
    def check(path,reason='',busy=False,loaded=False):
        script=path.read_text()
        for folder in ('Applications','Library','Volumes'):
            script=script.replace('/'+folder,str(home)+'/'+folder)
        script=script.replace('$(id -u)', '0').replace('0:0:',f'{uid}:{gid}:').replace("'0:0'",f"'{uid}:{gid}'")
        script=script.replace(' = 0 ]',' = '+str(uid)+' ]').replace('[ "0" = '+str(uid)+' ]','[ "0" = 0 ]')
        script=script.replace('chown 0:0','true').replace('install -d -o root -g wheel','install -d')
        script=script.replace('if pgrep -x ',('if true ' if busy else 'if false ')).replace('if launchctl print ',('if true ' if loaded else 'if false '))
        script=script.replace('$(stat -f %u /dev/console)',str(uid))
        for name in ('app','dir','ft'):
            assert not re.search('^'+name+'=/(?!'+str(home)[1:]+')',script,re.M)
        result=sp.run(['/bin/sh','-s','--','a','b','/'],input=script,text=True,cwd=home,capture_output=True)
        if reason:
            assert result.returncode and (reason=='blocked' or reason in result.stderr),(reason,result)
        else:assert result.returncode==0,result
    check(pre,'quit MountPoint',busy=True)
    check(pre,'Unregister',loaded=True)
    site=home/'Volumes/MountPoint'
    site.mkdir()
    check(pre,'Eject the MountPoint')
    site.rmdir()
    app.symlink_to('foreign')
    check(pre,'Unrecognized application')
    app.unlink()
    check(pre)
    check(module)
    # Use copies of actual extracted payloads, including the signed helper.
    for part in ['main.pkg','module.pkg']:
        run('ditto','--norsrc',src/part/'Payload',home)
    check(post)
    assert account.stat().st_mode&0o7777==0o600 and account.read_text().split()[0]==str(uid)
    check(module,'blocked')
    original=account.read_bytes()
    account.write_text('502 not-the-same-account\n')
    check(pre,'Another account')
    check(remove,'Another account')
    account.write_bytes(original)
    check(pre)
    pending=P(str(job)+'.pending')
    pending.write_text('changed\n')
    check(post,'Console account changed')
    check(pre)
    check(post)
    assert account.read_bytes()==original
    check(remove,'Prepare for removal',loaded=True)
    assert job.is_file() and app.is_dir()
    check(remove)
    assert not account.exists() and not job.exists() and not app.exists() and ft.exists()
    print('PASS simulated clean install, update, removal, account continuity, busy and foreign paths')
with tempfile.TemporaryDirectory(prefix='MP-Package-',dir='/private/tmp') as tmp:
    work=P(tmp)
    src=work/'install'
    rem=work/'remove'
    extract(P(sys.argv[1]).resolve(),src,dict(main=True,module=not P('/Applications/fuse-t.app').exists()))
    extract(P(sys.argv[2]).resolve(),rem,dict(remove=True))
    assert not (rem/'remove.pkg/Payload').exists()
    spec=ET.parse(src/'Distribution')
    assert spec.find('options').get('hostArchitectures')=='arm64'
    assert spec.find('.//os-version').get('min')=='26.0'
    for lang in ('de', 'en', 'es', 'fr', 'it', 'pl', 'pt', 'tr', 'ru', 'uk', 'hy', 'hi', 'zh-Hans', 'zh-Hant', 'ja', 'ko'):
        for folder,name in [(src,'welcome'),(src,'finish'),(rem,'remove')]:
            assert (folder/'Resources'/(lang+'.lproj')/(name+'.html')).stat().st_size>150
    for part in [src/'main.pkg',src/'module.pkg']:
        info=ET.parse(part/'PackageInfo')
        assert info.getroot().get('relocatable')=='false' and not info.findall('relocate/bundle')
        for line in run('lsbom',part/'Bom').decode().splitlines():
            f,mode,owner,*_=line.split('\t')
            assert owner=='0/0' and not int(mode,8)&0o022 and int(mode,8)&0o004,f
            if f.endswith('/local.mountpoint.sdaccess'):assert mode=='100755'
    app=src/'main.pkg/Payload/Applications/MountPoint.app'
    ft=src/'module.pkg/Payload/Applications/fuse-t.app'
    job=src/'main.pkg/Payload/Library/PrivilegedHelperTools/local.mountpoint.sdaccess'
    verify(app,'identifier "local.mountpoint.mac"')
    verify(job,'identifier "local.mountpoint.sdaccess"')
    verify(ft,'anchor apple generic and certificate leaf[subject.OU] = "6DY7Z4SVDZ"')
    # Keep the first-run trust policy in sync with the actual nested package.
    setup=(P(__file__).resolve().parents[1]/'Setup.swift').read_text()
    rule=re.search(r'static let hostRule = #"(.*?)"#',setup)[1]
    verify(ft,rule)
    assert plistlib.loads((app/'Contents/Info.plist').read_bytes())['CFBundleShortVersionString']=='1.6.0'
    assert (app/'Contents/Resources/SourceUpdate.py').read_bytes()==(P(__file__).resolve().parents[1]/'SourceUpdate.py').read_bytes()
    for tool,guest in [('FormatVolume','Format'),('JournalVolume','Repair')]:
        binary=app/'Contents/Helpers'/tool
        verify(binary)
        assert cdh(binary) not in job.read_bytes(), f'Do not grant {tool} unattended service access'
        assert (app/'Contents/Resources/Linux'/(guest+'.cpio.gz')).is_file()
    for name in ('BridgeEngine','LinuxVolume'):
        assert cdh(app/'Contents/Helpers'/name) in job.read_bytes(),name
    for path in [src/'main.pkg/Scripts/postinstall',rem/'remove.pkg/Scripts/postinstall']:
        assert hashlib.sha256(job.read_bytes()).hexdigest() in path.read_text()
        assert cdh(app) in path.read_bytes()
    for p in work.glob('*/*.pkg/Scripts/*'):
        run('/bin/sh','-n',p)
    privacy(work)
    print('PASS Installer choices, versions, locales, permissions, signatures, client hashes and private paths')
    lifecycle(work,src,rem/'remove.pkg/Scripts/postinstall')
