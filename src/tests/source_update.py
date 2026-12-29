# SPDX-License-Identifier: GPL-2.0-or-later
"""Offline fixtures for the direct updater. Run /usr/bin/python3 -I -B -S src/tests/source_update.py."""
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import plistlib
import shutil
import tempfile
import unittest
from unittest.mock import Mock, patch
import zipfile

spec = importlib.util.spec_from_file_location('worker', Path(__file__).resolve().parents[1] / 'SourceUpdate.py')
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)

VERSION = '1.20.3'
PREFIX = 'MountPoint-' + VERSION + '/'
TAG_URL = 'https://api.github.com/repos/NeverStock/MountPoint/git/trees/v1.20.3?recursive=1'
ARCHIVE_URL = 'https://github.com/NeverStock/MountPoint/releases/download/v1.20.3/MountPoint-1.20.3-source.zip'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def fixture(*, identifier='local.mountpoint.mac', version=VERSION, extra=None):
    info = plistlib.dumps(dict(CFBundleIdentifier=identifier, CFBundleShortVersionString=version))
    files = [('src/Info.plist', info, '100644'), ('scripts/build.sh', b'fixture', '100755')]
    if extra:
        files.append(extra)
    tree = {'truncated': False, 'tree': [dict(path='src', type='tree', mode='040000')]}
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w') as archive:
        for name, data, mode in files:
            entry = zipfile.ZipInfo(PREFIX + name)
            entry.create_system = 3
            entry.external_attr = int(mode, 8) << 16
            archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED)
            blob = hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()
            tree['tree'].append(dict(path=name, type='blob', size=len(data), mode=mode, sha=blob))
    return buf.getvalue(), tree


class UpdateTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.archive = self.root / 'source.zip'
        self.destination = self.root / 'packages'
        self.destination.mkdir(mode=0o700)
        self.cache = self.root / 'cache'
        self.cache.mkdir(mode=0o700)
        self.mock(worker, 'progress')
        # A regression may never start an external program, even on a failure path.
        self.mock(worker.subprocess, 'Popen', side_effect=AssertionError('Unexpected child process'))
        self.mock(worker.shutil, 'disk_usage', return_value=Mock(free=8_000_000_000))

    def mock(self, owner, attr, **kwargs):
        stub = patch.object(owner, attr, **kwargs)
        self.addCleanup(stub.stop)
        return stub.start()

    def reject(self, func, *args, code=worker.INTEGRITY):
        with self.assertRaises(worker.Failure) as failure:
            func(*args)
        self.assertEqual(failure.exception.args, (code,))

    def test_valid_contents_and_modes(self):
        data, tree = fixture()
        self.archive.write_bytes(data)
        folder = self.root / 'source'
        worker.extract_verified(self.archive, sha(data), tree, folder, VERSION)
        self.assertEqual((folder / 'scripts/build.sh').read_bytes(), b'fixture')
        self.assertEqual((folder / 'scripts/build.sh').stat().st_mode & 0o777, 0o755)
        self.assertEqual((folder / 'src/Info.plist').stat().st_mode & 0o777, 0o644)

    def test_unsafe_entries_even_if_present_in_tree(self):
        for i, (name, mode) in enumerate([('../escaped', '100644'), ('foo/../../escaped', '100644'),
                                           ('.git/config', '100644'), ('x\\y', '100644'),
                                           ('link', '120000'), ('link', '160000')]):
            with self.subTest(name=name, mode=mode):
                data, tree = fixture(extra=(name, b'../escaped', mode))
                self.archive.write_bytes(data)
                self.reject(worker.extract_verified, self.archive, sha(data), tree,
                            self.root / str(i), VERSION)
                self.assertFalse((self.root / 'escaped').exists())

    def test_tag_mismatch(self):
        for case in ('digest', 'truncated', 'extra', 'missing', 'duplicate', 'mode', 'contents', 'size', 'tag'):
            with self.subTest(case=case):
                data, tree = fixture()
                self.archive.write_bytes(data)
                rows = tree['tree']
                if case == 'truncated':
                    tree['truncated'] = True
                elif case == 'extra':
                    rows.pop()
                elif case == 'missing':
                    rows.append(dict(rows[-1], path='extra'))
                elif case == 'duplicate':
                    rows.append(rows[-1].copy())
                elif case == 'mode':
                    rows[-1]['mode'] = '100644'
                elif case == 'contents':
                    rows[-1]['sha'] = '0'*40
                elif case == 'size':
                    rows[-1]['size'] += 1
                self.reject(worker.extract_verified, self.archive, '0'*64 if case == 'digest' else sha(data),
                            tree, self.root / case, '1.20.4' if case == 'tag' else VERSION)

    def test_reject_untrusted_urls_and_redirects(self):
        fake = self.mock(worker, 'run', return_value=b'302 https://example.org/asset')
        for url in ('http://github.com/x', 'file:///tmp/file', 'https://github.com@evil.test/x',
                    'https://evil.github.com/x', 'https://github.com/x#frag', 'https://github.com/x y'):
            self.reject(worker.download, url, self.archive, 1024)
        fake.assert_not_called()
        self.reject(worker.download, ARCHIVE_URL, self.archive, 1024)
        self.assertEqual(fake.call_count, 1)

    def test_refuse_before_build(self):
        build = self.mock(worker, 'build')
        inputs = self.mock(worker, 'inputs')
        download = self.mock(worker, 'download')
        for version, digest in (('01.2.3', '0'*64), ('1.2.3/..', '0'*64), (VERSION, 'g'*64)):
            self.reject(worker.prepare, version, digest, self.destination, self.cache)
        download.assert_not_called()
        for overrides in ({'identifier': 'unknown.app'}, {'version': '1.20.2'}):
            data, tree = fixture(**overrides)
            responses = {ARCHIVE_URL: data, TAG_URL: json.dumps(tree).encode()}
            download.side_effect = lambda url, path, limit: path.write_bytes(responses[url])
            self.reject(worker.prepare, VERSION, sha(data), self.destination, self.cache)
        inputs.assert_not_called()
        build.assert_not_called()
        self.assertEqual(list(self.destination.iterdir()), [])

    def test_input_pins_and_cache(self):
        source = self.root / 'source'
        (source / 'packaging').mkdir(parents=True)
        (source / 'src/Linux').mkdir(parents=True)
        fixed = dict(FT_URL='https://github.com/macos-fuse-t/fuse-t/releases/download/1.2.9/fuse-t-macos-installer-1.2.9.pkg',
                     FT_SHA=sha(b'pkg'), ZIG_URL='https://files.pythonhosted.org/packages/aa/bb/ziglang-1.whl',
                     ZIG_SHA=sha(b'wheel'), APK='https://dl-cdn.alpinelinux.org/alpine/v3.25/main/aarch64/')
        pins = source / 'packaging/source-inputs.json'
        apks = source / 'src/Linux/packages.json'
        pins.write_text(json.dumps(fixed))
        apks.write_text(json.dumps({'../escape.apk': [sha(b'apk')]}))
        self.reject(worker.resources, source)
        apks.write_text(json.dumps({'pkg.apk': [sha(b'apk')]}))
        for bad in [dict(FT_URL='https://github.com/unknown/asset'), dict(APK='https://example.org/'),
                    dict(ZIG_SHA='invalid'), dict(ZIG_URL='https://files.pythonhosted.org/bad.whl')]:
            pins.write_text(json.dumps(dict(fixed, **bad)))
            self.reject(worker.resources, source)
        pins.write_text(json.dumps(fixed))
        responses = {fixed['FT_URL']: b'pkg', fixed['ZIG_URL']: b'wheel', fixed['APK']+'pkg.apk': b'apk'}
        transfer = self.mock(worker, 'download', side_effect=lambda url, path, limit: path.write_bytes(responses[url]))
        def copy(args, cwd, timeout):
            self.assertEqual(args[:2], ['/bin/cp', '-c'])
            shutil.copyfile(*args[2:])
        self.mock(worker, 'run', side_effect=copy)
        worker.inputs(source, self.root / 'first', self.cache)
        self.assertEqual(transfer.call_count, 3)
        transfer.reset_mock()
        worker.inputs(source, self.root / 'warm', self.cache)
        transfer.assert_not_called()
        poisoned = self.cache / sha(b'pkg')
        poisoned.write_bytes(b'corrupt')
        worker.inputs(source, self.root / 'repaired', self.cache)
        self.assertEqual(transfer.call_count, 1)
        self.assertEqual(poisoned.read_bytes(), b'pkg')
        poisoned.unlink()
        victim = self.root / 'untouched'
        victim.write_bytes(b'pkg')
        poisoned.symlink_to(victim)
        responses[fixed['FT_URL']] = b'bad download'
        self.reject(worker.inputs, source, self.root / 'bad', self.cache)
        self.assertEqual(victim.read_bytes(), b'pkg')
        self.assertTrue(poisoned.is_symlink())


if __name__ == '__main__':
    unittest.main()
