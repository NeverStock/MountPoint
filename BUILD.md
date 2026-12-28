# Build MountPoint 1.4.0

Use an Apple silicon Mac with macOS 26 or later, Apple Command Line Tools or Xcode with the macOS 26 SDK or newer, Python 3.9+ with pip, and a clean source directory without spaces. Run as an ordinary signed-in user. Allow several gigabytes of scratch space. The package checks use the console account. The UI tests need a graphical login session.

```sh
bash scripts/build.sh
cd out/artifacts
shasum -a 256 -c SHA256SUMS
```

This downloads [FUSE-T 1.2.9](https://github.com/macos-fuse-t/fuse-t/releases/tag/1.2.9), the Zig 0.13.0 arm64 wheel and the APKs listed in [the guest lockfile](src/Linux/packages.json). It verifies hashes, extracts the upstream package without running its installer, builds the app and guest, tests policy, translations and installer scripts, and produces two **unsigned local test packages**. The app and its own helpers use ad hoc signatures. No prebuilt MountPoint, macFUSE, developer account or installer privileges are needed for the build. To reuse a downloaded upstream package, set `FUSE_T_PKG` to its absolute path. Build into a fresh checkout each time.

```text
out/artifacts/
  MountPoint-1.4.0-arm64-LOCAL.pkg
  Remove-MountPoint-1.4.0-arm64-LOCAL.pkg
  SHA256SUMS
```

The package test only asks macOS Installer to show the selected components. It extracts both products, checks signatures and permissions, and runs copies of the scripts with paths and system identities adapted to a private, unprivileged test directory. It never calls the macOS install operation. Developer ID signing is covered in [the release checklist](docs/RELEASE.md).

## Homebrew

See the [tap build and test guide](docs/HOMEBREW.md). The formula stages the verified dependencies and uses `scripts/build.sh --homebrew` with its private input directory. End users run `brew install` followed by `mountpoint-setup install`. The latter opens the installer for the user to complete setup in macOS.

## Filesystem tests

Use a disposable test Mac with no active MountPoint sessions, the tested FSKit extension enabled, the socket directory accessible and a known working mkntfs build. Leave physical storage disconnected. This additional suite mounts disposable disk images and runs the guest VM. The build-only workflow never runs it.

```sh
MKNTFS=/absolute/path/to/mkntfs bash scripts/test-images.sh
```

The NTFS harness tests the mount, data copy, normal unmount, directory retirement and native readback twice. The guest harness creates test filesystems inside a test-only Linux image, then exercises automatic read/write and read-only policies for each supported Linux/ZFS format. Run once per clean checkout. Signing and macOS privacy prompts must be validated separately on a fresh machine.

## Format tests

Run `python3 src/tests/format.py "$PWD/out/MountPoint.app"` on a test Mac after building. The test target formats only temporary virtual disk images, checks for stale partition layouts and verifies the filesystems after reconnecting the images. The normal application rejects disk images for formatting. [Read the formatting limits](docs/1.4.0.md#format-a-drive) before using a physical drive.

## Project layout

| Path | Purpose |
| --- | --- |
| `src/Bridge.swift`, `src/Panel.swift`, `src/Setup.swift` | Menu bar agent, disposable window, first-run assistant |
| `src/Inventory.swift`, `src/Format/` | Drive list, erase checks, NTFS formatter and offline ext4 guest |
| `src/Volume.swift`, `src/FinderVolume.cpp` | Mount lifecycle and local FSKit transport |
| `src/SDPolicy.c`, `src/Account.h`, `src/ExternalMedia.h` | Account, client identity, device eligibility and format checks |
| `src/Linux/` | On-demand virtualization host, guest and package lockfile |
| `src/installer/`, `src/package.sh` | First install, update and exact-build removal packages |
| `build/`, `src/tests/` | Source for the offline and image tests |
| `out/` | Generated files only. Keep it out of version control. |
