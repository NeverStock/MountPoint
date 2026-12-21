#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Offline checks for the public Git index. No installation or network access."""
import hashlib
import os
from pathlib import Path, PurePosixPath
import re
import subprocess
import tarfile
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / 'src/vendor'
ARCHIVES = {'ntfs-3g_ntfsprogs-2026.11.30.tgz', 'OpenMacFUSE.tar.gz'}
PRIVATE = re.compile(
    rb'(?:-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----|github_pat_[a-zA-Z0-9_]{25,}'
    rb'|gh[pousr]_[a-zA-Z0-9]{30,}|AKIA[A-Z0-9]{16}|xox[baprs]-[A-Za-z0-9-]{15,}'
    rb'|https?://[^/\s:@]+:[^/\s@]+@|/Users/[a-zA-Z0-9._-]+/|/var/folders/[\w-]{2}/[\w-]{12,})'
)
DISALLOWED = re.compile(
    r'(^|/)(?:out|dist|\.env[^/]*|\.git|\.DS_Store|Enrolled\.h|_CodeSignature|'
    r'package-identities|installer-directory|__pycache__|[^/]+\.(?:app|framework|dSYM))(/|$)'
    r'|\.(?:account|p12|p8|pfx|cer|pem|key|mobileprovision|provisionprofile|pkg|'
    r'dmg|ipsw|img|vmdk|sparseimage|log|dylib|o|a|so|pyc|zip|whl|apk|bin)$', re.I)
PROGRAMS = (b'\x7fELF', b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf', b'\xca\xfe\xba\xbe')

def check(ok, message):
    if not ok:
        raise SystemExit(message)

def inspect(name, data):
    check(not DISALLOWED.search(name), 'Unexpected generated or private file: ' + name)
    check(not PRIVATE.search(data), 'Review possible private data in ' + name)
    check(not data.startswith(PROGRAMS), 'Compiled program in ' + name)

def archive(path):
    seen = set()
    with tarfile.open(path, 'r:gz') as package:
        for item in package:
            name = PurePosixPath(item.name)
            check(not name.is_absolute() and '..' not in name.parts and name not in seen,
                  'Unexpected path in ' + path.name)
            seen.add(name)
            if item.isdir():
                continue
            check(item.isfile(), 'Special file in ' + path.name)
            inspect(item.name, package.extractfile(item).read())
    check(seen, 'Empty archive: ' + path.name)
    return len(seen)

def main():
    subprocess.run(['git', 'diff', '--quiet', '--'], cwd=ROOT, check=True)
    entries = subprocess.check_output(['git', 'ls-files', '--stage', '-z'], cwd=ROOT)
    files = {}
    for row in entries.decode().split('\0'):
        if not row:
            continue
        meta, name = row.split('\t', 1)
        mode, _, stage = meta.split()
        path = ROOT / name
        check(mode in ('100644', '100755') and stage == '0' and path.resolve() == path
              and path.is_file(), 'Unexpected entry: ' + name)
        files[name] = path
    check('src/vendor/SHA256' in files, 'Missing vendor manifest')
    verified = set()
    for line in (VENDOR / 'SHA256').read_text().splitlines():
        digest, name = line.split()
        check(Path(name).name == name and 'src/vendor/' + name in files, 'Invalid manifest path')
        check(hashlib.sha256((VENDOR / name).read_bytes()).hexdigest() == digest,
              'Changed vendor source: ' + name)
        verified.add(name)
    check(verified | {'SHA256'} == {p.name for p in files.values() if p.parent == VENDOR}
          and ARCHIVES <= verified, 'Vendor inventory mismatch')
    count = 0
    for name, path in files.items():
        data = path.read_bytes()
        inspect(name, data)
        if path.suffix in ('.tgz', '.gz'):
            check(path.parent == VENDOR and path.name in ARCHIVES, 'Unexpected archive: ' + name)
            count += archive(path)
        elif path.suffix == '.png':
            check(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid screenshot or icon: ' + name)
        else:
            check(b'\0' not in data, 'Review non-text file: ' + name)
            data.decode('utf-8')
        if path.suffix != '.md':
            continue
        for target in re.findall(r'\]\(([^)]+)\)|<img [^>]*src="([^"]+)"', data.decode()):
            link = urlsplit(target[0] or target[1])
            if link.scheme or not link.path:
                continue
            relative = os.path.relpath(path.parent / unquote(link.path), ROOT)
            check(relative in files or any(n.startswith(relative + '/') for n in files),
                  'Untracked link from ' + name + ' to ' + relative)
    print('PASS', len(files), 'tracked files,', count, 'vendor entries and local links')

if __name__ == '__main__':
    main()
