# Access and privacy

MountPoint 1.2.3 is a test build. Keep backups, start with trusted media, and leave the connection policy on Manual for unknown devices. Enabling automatic writes applies to newly discovered eligible drives as well as previously seen ones. Use per-volume exceptions when possible.

The installer binds the privileged service to the active console account on the destination Mac. The root-owned record contains a UID and directory-service UUID. The service checks the console user, the requester and the signed identity of the appropriate client on access. It accepts supported physical external devices and removable SD cards. Internal system storage, disk images and network drives are excluded from privileged access. Image tests use a separate test build.

The service passes a checked descriptor to the appropriate driver. Account changes, client rebuilds, unsupported layouts and missing approvals can prevent access. A manually requested session can use the macOS authorization dialog. The app does not store a password.

macOS may classify the local NTFS transport as a network volume. The network volumes permission is broad. The optional service may also require Full Disk Access. The application itself does not require Full Disk Access. The Linux guest has no network interface and no shared host folders.

Report suspected security or data integrity issues privately to the repository maintainer. Use GitHub private vulnerability reporting if available. Do not send private keys, account IDs, disk images, personal filenames or unredacted logs.
