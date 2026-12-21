<img src="src/Icon.png" alt="" width="88" align="right">

# MountPoint

[Build](BUILD.md) | [Security](SECURITY.md) | [Changelog](CHANGELOG.md)

Use NTFS, ext2/3/4, Btrfs, XFS and ZFS drives in Finder. Choose a default connection mode, override it per volume and eject from Finder. New installations start in manual mode.

**MountPoint 1.2.4 for Apple silicon and macOS 26 or later.** MountPoint builds locally without a paid Apple Developer account or macFUSE. Linux and ZFS writes are experimental. Start with a trusted drive and a backup.

<img src="docs/en-sidebar.png" alt="MountPoint showing a writable NTFS volume in Finder and a per-volume rule" width="548">

The screenshot uses simulated drive data.

## Supported drives

| Format | How it works | Limits |
| --- | --- | --- |
| NTFS | NTFS-3G and a local FSKit view. No Linux VM. | macOS provides native read-only access. A service-backed write session can appear in Finder’s Locations. |
| ext2, ext3, ext4, Btrfs, XFS | Linux guest started on demand, with a 512 MiB memory limit | Experimental writes. One data partition, single-device Btrfs. |
| ZFS | OpenZFS in the same isolated guest | Experimental. One healthy, unencrypted pool on a single partition, one filesystem. |

One session at a time. No Intel build, LUKS, LVM, degraded pools, multi-device arrays, forced repairs or child dataset selection. A Linux or ZFS volume may be accessible through **Show in Finder** without a sidebar entry. See [guest restrictions](src/Linux/README.md) before using Linux permissions, ownership or extended attributes.

## Install with Homebrew

Install [Homebrew](https://brew.sh/) and Apple Command Line Tools first. Allow several GB for the build and keep an internet connection available. Review the [formula](https://github.com/NeverStock/homebrew-mountpoint/blob/main/Formula/mountpoint.rb) before installing.

~~~sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
~~~

Homebrew downloads the source ZIP from GitHub Releases, verifies its SHA-256 against the formula and builds the packages locally. The last command opens macOS Installer. Approve installation while signed in to the intended account and continue at step 3 below. Keep the matching removal package. See the [Homebrew guide](docs/HOMEBREW.md) for trust, updates and removal.

## Build and set up

If you used Homebrew, start at step 3.

1. In a clean checkout with Apple’s developer tools, run `bash scripts/build.sh`. Read [the build guide](BUILD.md) for requirements and the test procedure. The build does not install anything.
2. Quit any previous MountPoint session. Run your locally built MountPoint package in `out/artifacts` while signed in to the account that will use it. Review the installer and approve it on the Mac. Keep the matching removal package.
3. Open MountPoint from Applications. Enable **fuse-t** in File System Extensions and click **Check again** in the assistant. If this account has no FUSE-T container, MountPoint opens the verified FUSE-T app to initialize it. You can leave FUSE-T closed. If macOS requests confirmation, keep the prefilled name `s` and location inside `6DY7Z4SVDZ.org.fuset.fskit-srv`, then click **Create**. If this folder already exists, you may be asked to select it instead. No kernel extension is needed.
4. Choose whether to register the drive service. Approve MountPoint in Login Items if requested. The separate launch-at-login preference is optional. You can rerun **Set up MountPoint** from the menu bar.
5. Start with a trusted test drive. Back up data before enabling writes. Close files before ejecting. Wait for MountPoint to confirm that the drive can be removed and eject any remaining sibling volumes before unplugging.

## Permissions and distribution

The service is bound to the signed-in account during installation. macOS may request additional permissions for storage or network volumes. Network volume access covers other network volumes too. Full Disk Access is broad. If needed, review the request for `local.mountpoint.sdaccess`, never the main app. See [access and privacy](SECURITY.md) and [update and removal](docs/RELEASE.md).

The interface follows macOS or your selection in the language menu. Available languages include German, English, Spanish, French, Italian, Polish, Portuguese, Turkish, Russian, Ukrainian, Armenian, Hindi, Simplified Chinese, Traditional Chinese, Japanese and Korean. MountPoint source is licensed under [GPL-2.0-or-later](LICENSE). The [third-party components](THIRD_PARTY.md) have their own terms, including restrictions on commercial use of FUSE-T. No installer packages, account records, private keys or service registrations are included in this source tree.
