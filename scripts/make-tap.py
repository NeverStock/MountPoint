#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Generate a Homebrew tap and keep the release assets separate. No network access."""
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

def tracked(source):
    # Only public files in the Git index. Never recurse into a user's checkout.
    rows = subprocess.check_output(['git', 'ls-files', '--stage', '-z'], cwd=source)
    paths = []
    for row in rows.decode().split('\0'):
        if not row:
            continue
        meta, name = row.split('\t', 1)
        mode, _, stage = meta.split()
        path = source / name
        if (mode not in ('100644', '100755') or stage != '0' or path.resolve() != path
                or not path.is_file() or name.split('/')[0] in ('out', 'dist')
                or path.suffix.lower() in {'.pkg','.img','.ipsw','.pem','.key','.p12','.p8','.log','.mobileprovision'}
                or any(p.startswith('.env') for p in path.parts)):
            raise SystemExit('Refusing non-source path ' + name)
        paths.append((name, int(mode, 8)))
    if 'scripts/build.sh' not in dict(paths):
        raise SystemExit('Run in a complete Git checkout with tracked build scripts.')
    subprocess.run(['git', 'diff', '--quiet', '--'], cwd=source, check=True)
    return paths

def write_zip(path, version, paths):
    with zipfile.ZipFile(path, 'x') as z:
        for name, mode in paths:
            info = zipfile.ZipInfo(f'MountPoint-{version}/{name}', (2026,1,1,0,0,0))
            info.create_system = 3
            info.external_attr = mode << 16
            z.writestr(info, (ROOT/name).read_bytes(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)

def check_zip(archive, version, paths, source):
    # Check the published bytes, independent of the local ZIP compressor.
    with zipfile.ZipFile(archive) as z:
        prefix = f'MountPoint-{version}/'
        if sorted(z.namelist()) != sorted(prefix + name for name, _ in paths):
            raise SystemExit('Unexpected release archive inventory')
        for name, mode in paths:
            entry = z.getinfo(prefix + name)
            path = source / name
            if (entry.external_attr >> 16 != mode or entry.file_size != path.stat().st_size
                    or z.read(entry) != path.read_bytes()):
                raise SystemExit('Release archive differs from checkout: ' + name)

def resources(source):
    rows = [('fuse-t', FT_URL, FT_SHA), ('zig-arm64', ZIG_URL, ZIG_SHA)]
    packages = json.loads((source/'src/Linux/packages.json').read_text())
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
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument('--release-dir', type=Path, help='New directory for the ZIP and SHA256SUMS')
    mode.add_argument('--archive', type=Path, help='Existing release ZIP to verify against a checkout')
    ap.add_argument('--source-dir', type=Path, help='Clean checkout of the tag for --archive')
    args = ap.parse_args()
    if args.source_dir and not args.archive:
        ap.error('--source-dir requires --archive')
    source = (args.source_dir or ROOT).resolve()
    if not re.fullmatch('[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?', args.owner):
        ap.error('Use one GitHub owner name.')
    version = plistlib.loads((source/'src/Info.plist').read_bytes())['CFBundleShortVersionString']
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
        ap.error('Invalid version')
    subprocess.run([sys.executable, str(ROOT / 'scripts/check-source.py')], cwd=ROOT, check=True)
    dest = args.destination.resolve()
    if dest.exists():
        ap.error('Choose a new tap directory')
    name = f'MountPoint-{version}-source.zip'
    paths = tracked(source)
    if args.archive:
        archive = args.archive.resolve()
        if archive.name != name or not archive.is_file():
            ap.error('Expected release asset ' + name)
        subprocess.run(['git', 'diff', '--quiet', '--cached', 'HEAD', '--'], cwd=source, check=True)
    else:
        release = args.release_dir.resolve()
        if dest == release or dest in release.parents or release in dest.parents:
            ap.error('The tap and release directories must be separate')
        release.mkdir(parents=True, exist_ok=False)
        archive = release / name
        write_zip(archive, version, paths)
    check_zip(archive, version, paths, source)
    sha = hashlib.sha256(archive.read_bytes()).hexdigest()
    if args.release_dir:
        (release / 'SHA256SUMS').write_text(f'{sha}  {name}\n')
    url = f'https://github.com/{args.owner}/MountPoint/releases/download/v{version}/{name}'
    fields = {'OWNER': args.owner, 'VERSION': version, 'ARCHIVE': name,
              'SOURCE_URL': url, 'SOURCE_SHA': sha, 'RESOURCES': resources(source)}
    dest.mkdir(parents=True, exist_ok=False)
    (dest/'Formula').mkdir()
    for template, target in [('formula.rb.in','Formula/mountpoint.rb'),('README.md.in','README.md')]:
        s = (BREW/template).read_text()
        for key, val in fields.items():
            s = s.replace('@'+key+'@', val)
        (dest/target).write_text(s)
    shutil.copyfile(source/'LICENSE', dest/'LICENSE')
    print(f'{archive.name}: {sha}')
    print('Tap written to',dest)
if __name__=='__main__':
    main()
