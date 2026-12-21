# Third-party software

The MountPoint sources are GPL-2.0-or-later. Each dependency retains its own terms.

| Component | Source and terms |
| --- | --- |
| NTFS-3G 2026.11.30 | Source archive and checksums in [src/vendor](src/vendor). See its COPYING and [COPYING.LIB](docs/NTFS-3G-COPYING.LIB). Build modifications are in [prepare.py](src/prepare.py). |
| OpenMacFUSE | Source in src/vendor. See [MIT license](docs/OpenMacFUSE-MIT.txt), [notice](docs/OpenMacFUSE-NOTICE.txt) and the patches under src. |
| yyjson 0.12.0 | [Source and MIT license](src/vendor/YYJSON-LICENSE) |
| FUSE-T 1.2.9 | The build fetches the [official package](https://github.com/macos-fuse-t/fuse-t/releases/tag/1.2.9). The package includes its license. Review the [noncommercial terms](https://github.com/macos-fuse-t/fuse-t/blob/main/License.txt) and the separate LGPL terms for libfuse. Commercial use requires separate authorization from the vendor. |
| Linux guest | [Pinned Alpine packages](src/Linux/packages.json) include hashes, license identifiers, origins, packaging revisions and project URLs. The guest uses Linux, BusyBox and OpenZFS, among other components. |
| Zig 0.13.0 | Build tool fetched and verified by [prepare.sh](src/Linux/prepare.sh). |

## Before distributing binaries

Keep the source archive separate from the locally built PKGs. Review license compatibility and redistribution rights for the exact product. Include required notices and the corresponding sources, configuration, build scripts and relinking materials for the distributed versions. The Linux helper currently links the FUSE-T library statically. Review [BusyBox source distribution guidance](https://busybox.net/license.html) and [GPL v2 section 3](https://www.gnu.org/licenses/old-licenses/gpl-2.0.en.html#section3). The package lockfile alone does not supply those materials. This source release excludes the generated guest image and FUSE-T binaries.
