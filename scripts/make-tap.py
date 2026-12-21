#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prepare a standalone Homebrew tap. No git pushes or HTTP requests."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BREW = ROOT / 'packaging/brew'
ZIG_URL = ('https://files.pythonhosted.org/packages/e6/14/3587387c715175ed5bb103c94c0df554fabac5bc97de153e9eec2fa905aa/'
           'ziglang-0.13.0-py3-none-macosx_12_0_arm64.whl')
ZIG_SHA = '5408ad3a6cb342fb4e4e2351a3725adfcae82eaadebe85fdbbdad9c0ac8b1e24'
FT_URL = 'https://github.com/macos-fuse-t/fuse-t/releases/download/1.2.9/fuse-t-macos-installer-1.2.9.pkg'
FT_SHA = 'a1b893740ded8ea034f1acc522ded1144f4a567a1f416daef8c1441cf2662f7f'
APK = 'https://dl-cdn.alpinelinux.org/alpine/v3.25/main/aarch64/'

def tracked():
    # Only public files in the Git index. Never recurse into a user's checkout.
    rows = subprocess.check_output(['git', 'ls-files', '--stage', '-z'], cwd=ROOT)
    paths = []
    for row in rows.decode().split('\0'):
        if not row:
            continue
        meta, name = row.split('\t', 1)
        mode, _, stage = meta.split()
        path = ROOT / name
        if (mode not in ('100644', '100755') or stage != '0' or path.resolve() != path
                or not path.is_file() or name.split('/')[0] in ('out', 'dist')
                or path.suffix.lower() in {'.pkg','.img','.ipsw','.pem','.key','.p12','.p8','.log','.mobileprovision'}
                or any(p.startswith('.env') for p in path.parts)):
            raise SystemExit('Refusing non-source path ' + name)
        paths.append((name, int(mode, 8)))
    if 'scripts/build.sh' not in dict(paths):
        raise SystemExit('Run in a complete Git checkout with tracked build scripts.')
    subprocess.run(['git', 'diff', '--quiet', '--'], cwd=ROOT, check=True)
    return paths

def write_zip(path, version, paths):
    with zipfile.ZipFile(path, 'x') as z:
        for name, mode in paths:
            info = zipfile.ZipInfo(f'MountPoint-{version}/{name}', (2026,1,1,0,0,0))
            info.create_system = 3
            info.external_attr = mode << 16
            z.writestr(info, (ROOT/name).read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(path) as z:
        if z.testzip() is not None:
            raise SystemExit('Corrupt source ZIP')

def resources():
    rows = [('fuse-t', FT_URL, FT_SHA), ('zig-arm64', ZIG_URL, ZIG_SHA)]
    packages = json.loads((ROOT/'src/Linux/packages.json').read_text())
    for index, (name, spec) in enumerate(sorted(packages.items())):
        if not re.fullmatch(r'[a-zA-Z0-9._+~-]+\.apk', name):
            raise SystemExit('Bad APK name')
        rows.append((f'alpine-{index:02d}', APK+name, spec[0]))
    result = []
    for key, url, sha in rows:
        if not re.fullmatch(r'[a-f0-9]{64}', sha):
            raise SystemExit('Bad digest for '+key)
        result.append(f'  resource "{key}" do\n    url "{url}", using: :nounzip\n    sha256 "{sha}"\n  end')
    return '\n\n'.join(result)

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('destination', type=Path)
    ap.add_argument('--owner', default='OWNER', help='GitHub account or organization')
    args = ap.parse_args()
    if not re.fullmatch('[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?', args.owner):
        ap.error('Use one GitHub owner name.')
    version = plistlib.loads((ROOT/'src/Info.plist').read_bytes())['CFBundleShortVersionString']
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
        ap.error('Invalid version')
    subprocess.run([sys.executable, str(ROOT / 'scripts/check-source.py')], cwd=ROOT, check=True)
    paths = tracked()
    dest = args.destination.resolve()
    dest.mkdir(parents=True, exist_ok=False)
    (dest/'Formula').mkdir()
    (dest/'Source').mkdir()
    archive = dest/'Source'/f'MountPoint-{version}-source.zip'
    write_zip(archive, version, paths)
    sha = hashlib.sha256(archive.read_bytes()).hexdigest()
    fields = {'OWNER':args.owner,'VERSION':version,'ARCHIVE':archive.name,'SOURCE_SHA':sha,'RESOURCES':resources()}
    for template, target in [('formula.rb.in','Formula/mountpoint.rb'),('README.md.in','README.md'),('README.ru.md.in','README.ru.md')]:
        s = (BREW/template).read_text()
        for key, val in fields.items():
            s = s.replace('@'+key+'@', val)
        (dest/target).write_text(s)
    shutil.copyfile(ROOT/'LICENSE',dest/'LICENSE')
    (dest/'SHA256SUMS').write_text(f'{sha}  Source/{archive.name}\n')
    print(f'{archive.name}: {sha}')
    print('Tap written to',dest)
if __name__=='__main__':
    main()
