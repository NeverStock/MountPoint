# MountPoint 1.3.0 — User guide

[Deutsch](guide/de.md) / **English** / [Español](guide/es.md) / [Français](guide/fr.md) / [Italiano](guide/it.md) / [Polski](guide/pl.md) / [Português](guide/pt.md) / [Türkçe](guide/tr.md) / [Русский](guide/ru.md) / [Українська](guide/uk.md) / [Հայերեն](guide/hy.md) / [हिन्दी](guide/hi.md) / [简体中文](guide/zh-Hans.md) / [繁體中文](guide/zh-Hant.md) / [日本語](guide/ja.md) / [한국어](guide/ko.md)

Use one volume at a time. Back up important files and start with a drive you trust.

## Install MountPoint

On an Apple silicon Mac with macOS 26 or later, install [Homebrew](https://brew.sh/) and Apple Command Line Tools. Allow several GB of free space. Run these commands in Terminal.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Finish the local installation in the account that will use MountPoint. Run `mountpoint-setup path` and save both packages outside Homebrew. Only the matching uninstaller can remove this build.

> Homebrew builds the packages locally. They have no Developer ID signature or Apple notarization. No kernel extension is required.

## First launch

1. Open MountPoint in Applications. To repeat setup, click the MountPoint icon in the menu bar and choose **Set up MountPoint**.
2. Enable fuse-t under Login Items & Extensions → File System Extensions, then check again.
3. If FUSE-T opens, let it initialize. When prompted, select only `s` inside `6DY7Z4SVDZ.org.fuset.fskit-srv`. If it is missing, keep the proposed name and location and click **Create**.
4. Choose **Ask each time** to approve each session or **Enable service** for access without repeated password prompts. For the service, allow MountPoint to run in the background under **Login Items**, then click **Check again**.

> macOS may treat local NTFS access as network access. That permission also covers other network volumes.

## Work in Finder

Connect the drive and select the volume. For NTFS, close its files, click **Enable Writing** and confirm. Wait for **Read and write** before saving. Click **Show in Finder** or press ⇧⌘C in Finder.

If the volume already shows **Read and write**, open it under Locations in Finder and copy files or save from another app. NTFS normally opens read-only in macOS until you enable writing.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Start with **Read only**. Writes are experimental. Use a single data partition. Btrfs requires one device. ZFS requires a healthy, unencrypted pool with one filesystem. LUKS, LVM and arrays are unsupported. Do not rely on preserving Linux ownership, ACLs or extended attributes.

## Automatic mounting

New installations use manual mode. Automatic access needs the app running and the drive service available. The service alone does not turn on writing.

For automatic writing to one trusted drive only, use these settings. A global **Read and write** rule also covers new drives.

1. **When connected** → **Manually**
2. **For this volume** → **Read and write** → **Save**

**Exceptions**

These volumes have individual settings. Choose “Use default” to remove an exception. Changes take effect the next time you connect the drive.

Close the window to keep working from the menu bar. Set **Start MountPoint** to **At Login** to run in the background when you sign in. Select **Language** → **Use macOS Language** to follow macOS.

## Eject a drive

Close all files. Click ⏏ in Finder or **Eject** in MountPoint. Wait for **Safe to remove the drive**. If a read-only volume reappears, eject it too. If other partitions remain, eject the whole device in Disk Utility.

## Check for updates

While running, MountPoint checks GitHub daily for stable releases. Toggle **Check for updates daily** in the menu bar. Click the version at bottom left or choose **Check for Updates…**. A blue arrow means an update is available. **Later** hides the automatic prompt for this release.

If a drive was in use, eject it and check again. New connections pause during the build. Cancelling before **Continue** leaves the app and service running.

> If the Homebrew formula still points to an older release, try again later. Before updating, keep a copy of your current removal package.

Eject drives first. Choose **Update with Homebrew**. When the build is ready, **Continue** unregisters the service and quits MountPoint. Finish installation, reopen the app and review permissions. Without Homebrew or a checksum, choose **View on GitHub** for manual installation. Use the standard Homebrew installation in `/opt/homebrew`. If asked to trust the tap, review [its instructions](https://github.com/NeverStock/homebrew-mountpoint) first.

To update from Terminal, first choose **Prepare for update** in the menu bar. Finish installation and reopen MountPoint.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Troubleshooting

- If macOS blocks the service, review Full Disk Access for `local.mountpoint.sdaccess` only. This broad permission is unnecessary for the app. For one session, use **Request Approval** when available.
- The service didn’t answer both drivers. Check the installation account and background activity. After an update, you may need to register the service again.
- Could not mount the volume. Check that fuse-t is enabled under File System Extensions in System Settings.
- The drive is write-protected. Check the Lock switch.
- The drive is busy. Close any files open on it and try again.
- The NTFS check failed. If Windows was hibernating, shut it down fully. Check the drive in Windows and safely eject it.
- The drive disconnected before writing could be confirmed. Check your most recent files when you reconnect it.

## Remove MountPoint

Eject all drives. In the menu bar choose **Prepare for removal**. Run `mountpoint-setup remove` or open the matching removal package. Finish removal in Installer before running the command below for Homebrew. Shared FUSE-T components and settings remain.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../BUILD.md) / [SECURITY.md](../SECURITY.md) / [Linux / ZFS](../src/Linux/README.md)
