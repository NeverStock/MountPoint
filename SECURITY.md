# Access and privacy

Keep backups, start with trusted media and set **When connected** to **Manually** for unknown devices. Enabling automatic writes applies to newly discovered eligible drives as well as previously seen ones. Use per-volume exceptions when possible.

The installer binds the privileged service to the active console account on the destination Mac. The root-owned record contains a UID and directory-service UUID. The service checks the console user, the requester and the signed identity of the appropriate client on access. It accepts supported physical external devices and removable SD cards. Internal system storage, disk images and network drives are excluded from privileged access. Image tests use a separate test build.

The service passes a checked descriptor to the appropriate driver. Account changes, client rebuilds, unsupported layouts and missing approvals can prevent access. A manually requested session can use the macOS authorization dialog. The app does not store a password.

**NTFS journal recovery changes filesystem metadata.** The preview uses a read-only handle and a disposable snapshot in guest memory. The app requires a successful preview for the same insertion, confirmation of a current backup and a separate exclusive open before it writes. The automatic drive service cannot initiate recovery. If recovery fails after writes begin, changes may persist. Keep the drive connected until completion. See [supported layouts and limits](docs/1.5.0.md#supported-volumes-and-limits).

**Formatting erases the entire drive.** Automatic mounting and the drive service cannot initiate formatting. MountPoint requires a typed confirmation code and rechecks the device identity and partition layout before asking macOS to replace the partition map. Do not swap drives during the operation. macOS may ask for authorization after the old layout is gone. Cancelling at that point cannot restore it. See the [formatting limits](docs/1.4.0.md#format-a-drive).

macOS may classify the local NTFS transport as a network volume. The network volumes permission is broad. The optional service may also require Full Disk Access. The application itself does not require Full Disk Access. The Linux guest has no network interface and no shared host folders.

Report suspected security or data integrity issues privately to the repository maintainer. Use GitHub private vulnerability reporting if available. Do not send private keys, account IDs, disk images, personal filenames or unredacted logs.

## Release checks

The app sends an unauthenticated request to GitHub's latest release endpoint. GitHub receives standard connection metadata, including your IP address. The request does not include volume names, disk identifiers, account details or files. Daily checks are optional. MountPoint stores the last check time and the last version offered in local preferences.

Choosing **Update** downloads the release source ZIP from GitHub. MountPoint checks its SHA-256 against the release metadata and compares the files with the Git tree for the version tag before running the build. It also verifies dependencies, including cached copies. The build runs as the signed-in user. These checks depend on GitHub and the repository maintainer. They cannot establish that the source code itself is safe.

Choosing **Update with Homebrew** refreshes Homebrew and may add the public NeverStock/mountpoint tap. MountPoint checks the tap origin, formula version, archive URL and SHA-256 against the GitHub release.

Both methods produce local packages without Apple notarization. The drive service does not fetch or install updates. **Continue** unregisters the service and closes MountPoint before opening macOS Installer. If you cancel in Installer, reopen MountPoint and check the service in **Set up MountPoint**.
