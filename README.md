<p align="center">
  <img src="src/Icon.png" width="108" alt="">
</p>

<h1 align="center">MountPoint</h1>

<p align="center">
  A native disk utility for Apple silicon Macs.<br>
  Read and write NTFS, Linux and ZFS volumes in Finder.
</p>

<p align="center">
  <a href="#get-started">Install with Homebrew</a> &nbsp; | &nbsp;
  <a href="BUILD.md">Build from source</a> &nbsp; | &nbsp;
  <a href="docs/guide.md">User guides in 16 languages</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/volume-dark.png">
    <img src="docs/images/volume.png" width="548" alt="MountPoint showing a sample NTFS card with read and write access in Finder and a manual default for other volumes">
  </picture>
</p>

## Highlights

- **Finder integration.** Browse files, copy folders and save changes from your Mac apps. Check the access mode and available space in MountPoint.
- **External drives.** See connected drives and their volumes, including ones macOS could not mount. Check for write protection, encryption or an unrecognized filesystem.
- **[Drive formatting](docs/1.4.0.md#format-a-drive).** Create exFAT, FAT32, Mac OS Extended (Journaled), NTFS or ext4 on an eligible external drive. **Formatting erases the entire drive.** Back up your files first.
- **Per-volume settings.** Keep new drives in manual mode and automatically open a trusted drive for reading or writing. Change the default or add exceptions at any time.
- **NTFS support.** Write to NTFS drives through FUSE-T and FSKit. The optional drive service can mount eligible volumes without a password prompt each time.
- **[NTFS journal recovery](docs/1.5.0.md#check-and-recover-an-ntfs-journal).** If an interrupted session blocks writing, test recovery in memory while the original volume stays read-only. Back up your files before approving any changes.
- **Linux and ZFS support.** Open ext2, ext3, ext4, Btrfs, XFS and ZFS volumes in an isolated Linux guest that starts on demand. Write support for these formats is experimental.
- **Menu bar controls.** Close the window while a drive is in use, choose whether to start at login and switch between 16 interface languages.
- **[In-app updates](#update-mountpoint).** MountPoint can check GitHub daily and build a new release on your Mac without Homebrew. You choose when to download and install it.

## Get started

MountPoint runs on **Apple silicon Macs with macOS 26 or later**. Install Apple Command Line Tools with `xcode-select --install` in Terminal. Allow at least 4 GB of free space for the local build. For the first installation, use [Homebrew](https://brew.sh/) or [build from source](#build-from-source).

Review the [Homebrew formula](https://github.com/NeverStock/homebrew-mountpoint/blob/main/Formula/mountpoint.rb), then run these commands in Terminal.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Homebrew verifies the [release archive](https://github.com/NeverStock/MountPoint/releases/latest) and builds the packages locally. The last command opens macOS Installer. Complete the installation in the account that will use MountPoint. Keep the matching uninstaller.

**First launch.** Open MountPoint from Applications, enable **fuse-t** in File System Extensions and click **Check again**. Follow the setup assistant. Start with a trusted drive and back up your files before enabling writes.

The [1.3.0 user guide](docs/guide.md) covers setup, permissions, automatic mounting, safe ejection and removal in 16 languages. For newer features, see [direct updates](docs/1.6.0.md), [NTFS journal recovery](docs/1.5.0.md) and [drive status and formatting](docs/1.4.0.md).

For offline reading or printing, save the [HTML guide](https://github.com/NeverStock/MountPoint/raw/refs/heads/main/docs/MountPoint-1.3.0-Guide.html) and open it in your browser. All 16 languages are included.

## Update MountPoint

**On a version before 1.6.0?** [Upgrade once](docs/1.6.0.md#install-160) using Homebrew or a source build to get the new **Update** button.

From 1.6.0, click the version number to check GitHub at any time. To turn off automatic checks, clear **Check for updates daily** in the menu bar.

1. Eject drives in MountPoint and choose **Update**. MountPoint verifies the source archive and dependencies, then builds both packages locally. **Update with Homebrew** remains available with a supported Homebrew installation.
2. When the build is ready, choose **Continue**. MountPoint unregisters the drive service, quits and opens macOS Installer.
3. Confirm installation and reopen MountPoint. Follow the setup assistant if macOS requests approval again.

Direct updates keep the installer and its matching uninstaller in `~/Library/Application Support/MountPoint/Updates`. Save the pair for the version you install.

## Build from source

Use a clean checkout in a path without spaces. You'll need the macOS 26 SDK or later, Python 3.9 or later with pip, and internet access.

```sh
bash scripts/build.sh
(cd out/artifacts && shasum -a 256 -c SHA256SUMS)
```

Open the MountPoint installer in `out/artifacts`. Both build methods produce local packages without Developer ID signing or Apple notarization. See the [build instructions](BUILD.md) for requirements and tests.

## Compatibility

MountPoint opens one volume at a time. NTFS uses a local FSKit volume. The [Linux guest](src/Linux/README.md) uses up to 512 MiB of memory and supports one data partition. Btrfs requires a single device. ZFS requires a healthy, unencrypted pool on one partition with one filesystem.

LUKS, LVM, multi-device arrays, degraded pools, child dataset selection and forced repairs are outside the current scope.

## Development

The [Swift interface](src/Bridge.swift) uses AppKit and SwiftUI. [Disk Arbitration](src/Partition.swift) tracks device changes. The [NTFS backend](src/bridge.c) uses NTFS-3G, and the [Finder integration](src/FinderVolume.cpp) uses FUSE-T with FSKit.

See the [changelog](CHANGELOG.md), [Homebrew guide](docs/HOMEBREW.md) and [security reporting instructions](SECURITY.md).

## License

MountPoint is licensed under [GPL-2.0-or-later](LICENSE). [Third-party components](THIRD_PARTY.md) have their own terms. Commercial use of FUSE-T requires separate authorization.
