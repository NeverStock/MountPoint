# SPDX-License-Identifier: GPL-2.0-or-later
"""Private, unprivileged build worker. Invoked with /usr/bin/python3 -I -B -S."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit
import zipfile

PROJECT = 'NeverStock/MountPoint'
GITHUB = 'https://github.com/'
API = 'https://api.github.com/repos/' + PROJECT
MB = 1024 * 1024
TOOLS, SPACE, CONNECTION, INTEGRITY, BUILD, CANCELLED = range(20, 26)
HOSTS = {'github.com', 'api.github.com', 'release-assets.githubusercontent.com',
         'objects.githubusercontent.com', 'files.pythonhosted.org', 'dl-cdn.alpinelinux.org'}


class Failure(Exception):
    pass


def require(condition, code=INTEGRITY):
    if not condition:
        raise Failure(code)


def regular(path, limit):
    info = path.lstat()
    return stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and 0 < info.st_size <= limit


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(MB), b''):
            value.update(chunk)
    return value.hexdigest()


def progress(message):
    print(message, flush=True)


def run(command, cwd, timeout, code=BUILD, *, capture=False, env=None):
    # Child invocations cannot request passwords. Cancellation also stops any
    # compiler or curl child before cleaning its private scratch directory.
    with subprocess.Popen(command, cwd=cwd, stdin=subprocess.DEVNULL, env=env,
                          stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, start_new_session=True) as child:
        try:
            data = child.communicate(timeout=timeout)[0]
        except BaseException as exc:
            if child.poll() is None:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                child.wait()
            if isinstance(exc, subprocess.TimeoutExpired):
                raise Failure(code)
            raise
        require(child.returncode == 0, code)
        return data


def download(url, dest, limit):
    # Resolve HTTPS redirects individually, never replay cookies, auth headers
    # or curl configuration. Neither a release description nor a Location can
    # choose a local path, protocol or executable.
    for _ in range(5):
        parsed = urlsplit(url)
        require(parsed.scheme == 'https' and parsed.netloc in HOSTS and
                not parsed.fragment and not any(ord(c) < 33 for c in url))
        result = run(['/usr/bin/curl', '-q', '--globoff', '--proto', '=https', '--silent', '--fail',
                      '--connect-timeout', '15', '--max-time', '240', '--max-filesize', str(limit),
                      '--retry', '1', '--user-agent', 'MountPoint-Updater',
                      '--output', str(dest), '--write-out', '%{http_code} %{redirect_url}', url],
                     dest.parent, 510, CONNECTION, capture=True)
        status, _, location = result.decode('ascii').partition(' ')
        if status == '200':
            require(regular(dest, limit))
            return
        require(status in ('301','302','303','307','308') and location, CONNECTION)
        url = location
    raise Failure(CONNECTION)


def extract_verified(archive, sha, tree, source, version):
    require(regular(archive, 32*MB) and digest(archive) == sha)
    require(tree.get('truncated') is False and 0 < len(tree['tree']) <= 4096)
    expected = {}
    for item in tree['tree']:
        if item['type'] == 'tree':
            continue
        require(item['type'] == 'blob' and item['mode'] in ('100644', '100755'))
        require(item['path'] not in expected)
        expected[item['path']] = item
    prefix = 'MountPoint-' + version + '/'
    total = 0
    source.mkdir(mode=0o700)
    with zipfile.ZipFile(archive) as z:
        for entry in z.infolist():
            require(entry.filename.startswith(prefix) and entry.orig_filename == entry.filename)
            name = entry.filename[len(prefix):]
            require(not any(c in name for c in ('\\',':','\0')) and
                    all(part not in ('', '.', '..', '.git') for part in name.split('/')))
            row = expected.pop(name, None)
            total += entry.file_size
            require(row and row['size'] == entry.file_size <= 32*MB and total <= 96*MB
                    and entry.external_attr >> 16 == int(row['mode'], 8)
                    and entry.compress_type in (zipfile.ZIP_DEFLATED, zipfile.ZIP_STORED)
                    and not entry.flag_bits & 1)
            content = z.read(entry)
            # Git blob object IDs provide a second check against the tag.
            header = ('blob %d\0' % len(content)).encode()
            require(hashlib.sha1(header + content).hexdigest() == row['sha'])
            path = source / name
            path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with path.open('xb') as f:
                f.write(content)
            path.chmod(int(row['mode'], 8) & 0o755)
    require(not expected)
    info = plistlib.loads((source/'src/Info.plist').read_bytes())
    require(info['CFBundleIdentifier'] == 'local.mountpoint.mac' and
            info['CFBundleShortVersionString'] == version)


def resources(source):
    fixed = json.loads((source/'packaging/source-inputs.json').read_text())
    wheel = fixed['ZIG_URL'].rsplit('/',1)[-1]
    require(re.fullmatch(r'https://github\.com/macos-fuse-t/fuse-t/releases/download/[0-9.]+/fuse-t-macos-installer-[0-9.]+\.pkg', fixed['FT_URL']))
    require(re.fullmatch(r'https://files\.pythonhosted\.org/packages/[a-f0-9/]+/ziglang-[A-Za-z0-9._-]+\.whl', fixed['ZIG_URL']))
    require(re.fullmatch(r'https://dl-cdn\.alpinelinux\.org/alpine/v[0-9.]+/main/aarch64/', fixed['APK']))
    items = [('fuse-t.pkg', fixed['FT_URL'], fixed['FT_SHA']), (wheel, fixed['ZIG_URL'], fixed['ZIG_SHA'])]
    apks = json.loads((source/'src/Linux/packages.json').read_text())
    require(0 < len(apks) <= 96)
    for name, record in apks.items():
        require(re.fullmatch(r'[a-zA-Z0-9_+~-][a-zA-Z0-9._+~-]*\.apk', name))
        items.append((name, fixed['APK'] + name, record[0]))
    require(all(re.fullmatch('[a-f0-9]{64}', sha) for _, _, sha in items))
    return items


def inputs(source, folder, cache):
    folder.mkdir(mode=0o700)
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = cache.lstat()
    require(stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and not info.st_mode & 0o077)
    items = resources(source)
    for number, (name, url, sha) in enumerate(items, 1):
        progress('download %d %d' % (number, len(items)))
        stored = cache / sha
        path = folder / name
        if stored.exists() and regular(stored, 192*MB) and digest(stored) == sha:
            run(['/bin/cp', '-c', str(stored), str(path)], folder, 60)
        else:
            download(url, path, 192*MB)
            require(digest(path) == sha)
            # Cache only verified data. Never run a tool from the cache.
            with tempfile.TemporaryDirectory(dir=cache) as temp:
                copy = Path(temp)/'input'
                run(['/bin/cp', '-c', str(path), str(copy)], folder, 60)
                os.replace(copy, stored)
        require(digest(path) == sha)


def build(source, folder, work):
    progress('build')
    env = dict(PATH='/usr/bin:/bin:/usr/sbin:/sbin', LANG='en_US.UTF-8', HOME=str(work/'home'),
               TMPDIR=str(work/'tmp')+'/', MP_OFFLINE='1', MODE='local', PYTHONNOUSERSITE='1',
               ZIG_GLOBAL_CACHE_DIR=str(work/'zig'), ZIG_LOCAL_CACHE_DIR=str(work/'local'),
               CLANG_MODULE_CACHE_PATH=str(work/'modules'), SWIFT_MODULECACHE_PATH=str(work/'modules'))
    (work/'home').mkdir()
    (work/'tmp').mkdir()
    run(['/bin/bash', 'scripts/build.sh', '--offline', str(folder)], source, 1800, env=env)


def packages(source, version, destination):
    progress('verify')
    out = source/'out'
    app = out/'MountPoint.app'
    info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
    require(info['CFBundleShortVersionString'] == version and info['CFBundleIdentifier'] == 'local.mountpoint.mac')
    run(['/usr/bin/codesign','--verify','--deep','--strict',str(app)], source, 120, INTEGRITY)
    root = out/'artifacts'
    pkg = 'MountPoint-' + version + '-arm64-LOCAL.pkg'
    names = [pkg, 'Remove-' + pkg]
    require(all(regular(root/n, 384*MB) for n in names))
    hashes = [digest(root/n) for n in names]
    manifest = ''.join(h+'  '+n+'\n' for h,n in zip(hashes,names))
    require(regular(root/'SHA256SUMS',1024) and (root/'SHA256SUMS').read_text() == manifest)
    require(regular(out/'package-identities',256) and
            re.fullmatch(r'[0-9a-f]{40} [0-9a-f]{64}\n', (out/'package-identities').read_text()))
    for f in [root/n for n in names] + [root/'SHA256SUMS',out/'package-identities']:
        run(['/bin/cp','-c',str(f),str(destination/f.name)],source,60)
    require([digest(destination/n) for n in names] == hashes)
    progress('ready ' + ' '.join(hashes))


def prepare(version, sha, destination, cache):
    require(re.fullmatch(r'(?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2}', version)
            and re.fullmatch('[a-f0-9]{64}',sha))
    st = destination.lstat()
    require(stat.S_ISDIR(st.st_mode) and st.st_uid == os.getuid() and
            not st.st_mode & 0o077 and not any(destination.iterdir()))
    require(shutil.disk_usage('/private/tmp').free >= 4_000_000_000, SPACE)
    # Autotools requires a path without spaces. All scratch storage is discarded.
    with tempfile.TemporaryDirectory(prefix='mp-update.',dir='/private/tmp') as name:
        work = Path(name)
        archive, tree, source, folder = (work/n for n in ('release.zip','tree.json','source','inputs'))
        progress('download')
        download(GITHUB+PROJECT+'/releases/download/v'+version+'/MountPoint-'+version+'-source.zip', archive, 32*MB)
        download(API+'/git/trees/v'+version+'?recursive=1',tree,3*MB)
        extract_verified(archive,sha,json.loads(tree.read_bytes()),source,version)
        inputs(source,folder,cache)
        build(source,folder,work)
        packages(source,version,destination)


def cancel(*_):
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    raise Failure(CANCELLED)


if __name__ == '__main__':
    signal.signal(signal.SIGTERM,cancel)
    os.umask(0o077)
    try:
        require(os.getuid() >= 501 and os.getuid()==os.geteuid() and len(sys.argv)==4)
        require(Path('/dev/console').stat().st_uid == os.getuid(), BUILD)
        cache = Path.home()/'Library/Caches/local.mountpoint.mac/BuildInputs'
        prepare(sys.argv[1],sys.argv[2],Path(sys.argv[3]),cache)
    except Failure as err:
        sys.exit(err.args[0])
    except (ValueError, KeyError, TypeError, zipfile.BadZipFile, plistlib.InvalidFileException):
        sys.exit(INTEGRITY)
    except OSError as err:
        sys.exit(SPACE if err.errno==28 else BUILD)
