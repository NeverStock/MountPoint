# MountPoint user guide

[MountPoint](../README.md) | [Installation](../README.md#get-started) | [Access and privacy](../SECURITY.md)

## Set up MountPoint

1. Finish the installation while signed in to the account that will use MountPoint. Open **MountPoint** in Applications.
2. Enable **fuse-t** in File System Extensions and click **Check again** in MountPoint. No kernel extension is required.
3. If your account has no FUSE-T folder yet, MountPoint opens the verified FUSE-T app to initialize it. You can then close FUSE-T. If prompted, keep the name `s` inside `6DY7Z4SVDZ.org.fuset.fskit-srv` and click **Create**. If the folder already exists, select it.
4. Choose **Ask each time** or register the optional drive service. If prompted, approve MountPoint under background activity in Login Items. You can revisit **Set up MountPoint** from the menu bar.

**Permissions.** The installer ties the service to your account. If Full Disk Access is required, review the request for `local.mountpoint.sdaccess`. The main app does not need Full Disk Access. macOS can classify the local NTFS connection as a network volume. Granting network volume access also covers other network volumes. Review [access and privacy](../SECURITY.md) before granting either permission.

## Choose how a drive opens

Start with a trusted drive and a backup. Under **When connected**, choose the default for supported volumes. New installations start in manual mode. An automatic read/write default also applies to eligible drives you connect for the first time.

To enable writing automatically for just one drive, leave **When connected** set to **Manually**. Connect the drive and choose **Read and write** under **For this volume**. Changes take effect the next time you connect the drive. Review saved rules under **Exceptions**. The service can provide access to supported external devices and removable SD cards.

**Start MountPoint** controls whether the app launches in the background when you sign in. You can close the window and continue using the menu bar. The language menu lets you follow macOS or select a language.

## Work in Finder

Wait for **Read and write** before saving changes. A service-backed NTFS volume can appear under **Locations** in Finder. If a volume has no sidebar entry, click **Show in Finder** in MountPoint.

For Linux and ZFS volumes, start with read-only access. Writes are experimental. Review the [filesystem limits](../src/Linux/README.md) before working with permissions, ownership or extended attributes.

## Eject a drive

Close open files. Click ⏏ next to the volume in Finder or choose **Eject** in MountPoint. Wait for MountPoint to confirm that you can disconnect the drive. If other volumes on the same device remain mounted, eject those too. If asked to eject the entire drive, use Disk Utility before unplugging it.

## Check for updates

Starting with 1.3.0, MountPoint checks GitHub for stable releases once a day while running. In the menu bar, turn **Check for updates daily** off to disable background requests. You can still click the version in the lower-left corner of the window or choose **Check for Updates**. A blue arrow indicates a newer version. **Later** dismisses the automatic prompt for that release. Check manually to see it again.

1. Back up your files and keep the matching removal package. Eject any active MountPoint volume. Check again if the update was offered while a drive was connected.
2. Choose **Update with Homebrew** to refresh Homebrew, tap NeverStock/mountpoint and build the formula. This requires the standard Apple silicon Homebrew installation, developer tools, internet access and several gigabytes of free space. MountPoint pauses new connections during the build. If Homebrew requires a trust decision, review the [tap instructions](https://github.com/NeverStock/homebrew-mountpoint) before trying again.
3. After the package checks succeed, choose **Continue** to unregister the service and quit MountPoint. Finish the installation in macOS Installer. Reopen MountPoint and review the service permissions. Cancelling before **Continue** leaves the running app and service in place. Homebrew may already have built the new packages.

**View on GitHub** opens the release in your browser. Use this option for a [manual build](../BUILD.md) if Homebrew is unavailable or the release lacks a source checksum. If the tap has not caught up with a new release yet, try again later.

## Update or remove MountPoint

Keep the installer and matching removal package together. For a Homebrew build, run `mountpoint-setup path` and save both packages outside the Homebrew Cellar before upgrading. For a direct build, keep both packages from `out/artifacts`.

**Update with Homebrew.** Eject your drives and choose **Prepare for update** in the MountPoint menu. Run these commands, finish the installation and reopen MountPoint to review permissions.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

**Remove a Homebrew installation.** Eject your drives, choose **Prepare for removal** and run `mountpoint-setup remove`. Complete removal in macOS Installer before running `brew uninstall NeverStock/mountpoint/mountpoint`. The shared FUSE-T component and user settings remain.

For a direct build, use the same preparation commands in the menu and open the appropriate local package. See the [release guide](RELEASE.md) for details.
