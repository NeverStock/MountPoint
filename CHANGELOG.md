# Changes

## 1.6.0

- [Update MountPoint directly](docs/1.6.0.md) without installing Homebrew. The Homebrew option remains available.
- Check the source archive against its release checksum and tagged files, then reuse verified dependencies across builds.
- Keep the installer and matching uninstaller together after a direct build. Installation still requires confirmation in macOS.

## 1.5.0

- [Check an NTFS journal](docs/1.5.0.md#check-and-recover-an-ntfs-journal) and preview recovery in a temporary RAM snapshot on Apple silicon.
- Require an explicit backup confirmation and recheck the selected partition and journal before recovery. Automatic mounting never starts a repair.
- Check the result and reopen the volume read-only before the user enables writing.
- Add recovery controls and explanations in all 16 languages.

## 1.4.0

- Show external physical drives, native volumes and unmounted media with availability details.
- Show a card detected by the built-in SD reader even when macOS cannot initialize it, where the reader exposes this status.
- Add explicit whole-drive formatting for exFAT, FAT32, journaled HFS+, NTFS and ext4.
- Require typed confirmation and recheck device identity, partition layout and startup disk exclusions.
- Add localized controls in 16 languages and [image-based format tests](docs/1.4.0.md#local-verification).

## 1.3.0

- Check for stable GitHub releases daily or on demand. Users can disable scheduled checks.
- Offer a Homebrew update with a separate installer confirmation or a link to the exact release.
- Block new drive sessions during the build and require ejection before starting an update.
- Add update controls in 16 languages and refresh the Alpine package pins.

## 1.2.4

- Prevent a second read-only copy of an active NTFS volume from appearing in Finder when the Mac unlocks.
- Match the physical partition for the duration of the session. Release the guard before restoring read-only access.
- Add an image test for repeated mount requests, device identifier reuse and clean ejection.

## 1.2.3

- Show MountPoint in the window title and show only the version number in the footer.
- Localize the interface, setup, permission prompts and installer in 16 languages.
- Resolve regional language preferences and Chinese scripts in macOS order.
- Keep the service registration used by the local 1.2.2 migration build.

## 1.2.2 beta

- Added a standalone Homebrew tap generator, a local source build and an installer launcher. Homebrew verifies the pinned input archive and dependency checksums.
- Added package verification and a matching-build check before removal. Homebrew does not register or modify the privileged helper directly.
- Normalized the UI test fixture root for macOS temporary directories while preserving symlink rejection for real data.
- Added Homebrew installation instructions.

## 1.2.1 beta

- MountPoint now opens the verified FUSE-T application after FSKit approval during interactive setup if the current account has no FUSE-T container.
- The assistant waits up to five seconds for the container and offers a retry if initialization fails. If macOS prevents automatic folder creation, a system dialog lets the user confirm the exact socket folder. Existing folders use the selection dialog.
- Kept existing setup preferences. An existing FUSE-T session stays open. File system extension approval remains under the user's control.
- Added localized recovery instructions and tests for the companion signature, folder checks and first-run decisions.

## 1.2.0 beta

- Added a macOS installer and matching removal package for Apple silicon.
- Moved account binding to installation time and retained separate signature checks for the NTFS and Linux clients.
- Added the signed FSKit component for new installations, checks for existing versions and a localized first-run assistant.
- Added menu actions for setup, updates and removal. The default connection mode on new installations is manual.
- Added package tests, source build automation and GitHub Actions configuration.

See the [release checklist](docs/RELEASE.md) for remaining validation.
