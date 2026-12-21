#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prepare the first public source and tap repositories locally. Never push."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
ENV = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
ENV.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull,
           GIT_AUTHOR_NAME="MountPoint contributors", GIT_COMMITTER_NAME="MountPoint contributors",
           GIT_AUTHOR_EMAIL="contributors@mountpoint.invalid",
           GIT_COMMITTER_EMAIL="contributors@mountpoint.invalid")

def run(root, *args):
    subprocess.run(args, cwd=root, env=ENV, check=True)

def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root, env=ENV)

def files(root):
    return {p for p in git(root, "ls-files", "-z").decode().split("\0") if p}

def commit(root, expected, message):
    git(root, "init", "-q", "--template=", "-b", "main")
    git(root, "add", "-f", "--", *sorted(expected))
    if files(root) != expected:
        raise SystemExit("Unexpected public file inventory")
    git(root, "commit", "-qm", message)
    if git(root, "remote") or git(root, "status", "--porcelain"):
        raise SystemExit("Unexpected repository configuration or untracked files")
    git(root, "fsck", "--strict")
    return git(root, "rev-parse", "HEAD").decode().strip()

def prepare(stage, owner):
    source = stage / "MountPoint"
    tap = stage / "homebrew-mountpoint"
    release = stage / "release"
    release.mkdir()
    snapshot = files(ROOT)
    for name in sorted(snapshot):
        dst = source / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, dst)
        dst.chmod(0o755 if (ROOT / name).stat().st_mode & 0o111 else 0o644)
    version = plistlib.loads((source / "src/Info.plist").read_bytes())["CFBundleShortVersionString"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        raise SystemExit("Unexpected version number")
    notes = source / "docs" / (version + ".md")
    for file in (source / "README.md", source / "README.ru.md", notes):
        original = file.read_text()
        if "OWNER/" not in original:
            raise SystemExit("Run from the publication template with account markers")
        text = original.replace("OWNER/", owner + "/")
        if owner != "OWNER":
            text = re.sub(r" If the account is still a placeholder, [^\n]+\n", "\n", text)
            text = re.sub(r" Если вместо имени владельца видите шаблон, [^\n]+\n", "\n", text)
        file.write_text(text)

    ref = commit(source, snapshot, "Prepare MountPoint " + version + " source preview")
    run(source, sys.executable, "scripts/make-tap.py", str(tap), "--owner", owner)
    name = "MountPoint-" + version + "-source.zip"
    archive = tap / "Source" / name
    expected = {"README.md", "README.ru.md", "Formula/mountpoint.rb", "LICENSE",
                "SHA256SUMS", "Source/" + name}
    run(tap, "ruby", "-c", "Formula/mountpoint.rb")
    run(tap, "shasum", "-a", "256", "-c", "SHA256SUMS")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if ('sha256 "' + digest + '"') not in (tap / "Formula/mountpoint.rb").read_text():
        raise SystemExit("Formula does not reference the source checksum")
    prefix = "MountPoint-" + version + "/"
    with zipfile.ZipFile(archive) as z:
        if sorted(z.namelist()) != sorted(prefix + x for x in snapshot):
            raise SystemExit("Source archive file list differs from the repository")
        for path in snapshot:
            member = z.getinfo(prefix + path)
            if (z.read(member) != (source / path).read_bytes() or
                    (member.external_attr >> 16) & 0o777 != (source / path).stat().st_mode & 0o777):
                raise SystemExit("Source mismatch: " + path)
    tap_ref = commit(tap, expected, "Build MountPoint " + version + " from source with Homebrew")
    if owner != "OWNER":
        git(source, "tag", "v" + version, ref)
    shutil.copyfile(archive, release / name)
    (release / "SHA256SUMS").write_text(digest + "  " + name + "\n")
    run(release, "shasum", "-a", "256", "-c", "SHA256SUMS")
    shutil.copyfile(notes, stage / "RELEASE.md")
    (stage / "REVIEW.txt").write_text(
        ("TEMPLATE ONLY. Set the GitHub owner before publishing.\n" if owner == "OWNER" else "") +
        f"{owner}/MountPoint {ref}\n{owner}/homebrew-mountpoint {tap_ref}\n"
        f"Version {version}\nSHA-256 {digest}\nOnly the two files in release/ are release assets.\n")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--owner", default="OWNER")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?", args.owner):
        parser.error("Use a single GitHub username or organization")
    dest = args.destination.resolve()
    if dest.exists() or dest == ROOT or ROOT in dest.parents or not dest.parent.is_dir():
        parser.error("Choose an unused sibling path outside the checkout")
    run(ROOT, sys.executable, "scripts/check-source.py")
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        stage = Path(tmp) / "review"
        stage.mkdir()
        prepare(stage, args.owner)
        stage.rename(dest)
    print("Local review directory:", dest)

if __name__ == "__main__":
    main()
