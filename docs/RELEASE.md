# MountPoint 1.6.0 release checklist

The local packages have no Developer ID signature and must stay outside GitHub Releases. The source checkout contains no enrollment record, release credentials or PKG.

Direct updates and the [Homebrew formula](HOMEBREW.md) both use the versioned source ZIP attached to GitHub Releases. Keep the tag and archive identical. Review the formula, pinned dependencies, clean installation and removal before publication. The checklist for publishing Developer ID installers below is a separate release path.

## Prepare a source release

Review [the release notes](1.6.0.md) and the [Homebrew instructions](HOMEBREW.md). The public projects are MountPoint for the source and homebrew-mountpoint for the formula. Keep a separate private directory for installers, build logs, test results and previous builds.

For the first publication only, run the following offline command in a clean project checkout. Substitute the intended account or organization and choose a new directory outside the checkout.

~~~sh
python3 scripts/prepare-github.py ../review --owner YOUR_GITHUB_NAME
~~~

This prepares two new local histories with a neutral project identity and no remotes. Omitting the owner produces a template for review. Inspect both repositories, their initial commits and the source archive before publishing. Future updates should use the existing repositories and preserve their history. Rerun the tap generator with the same owner for each new release.

When ready to publish, use two empty GitHub repositories under the chosen account. Verify the build workflow on main and the commit targeted by the version tag. Publish the checked source archive and its checksum from the release directory as a pre-release. Verify both public files and test the candidate formula before publishing the tap. Keep binary installers and the Homebrew checkout out of release assets.

## Check direct updates

On a disposable Apple silicon Mac with Apple Command Line Tools, test from a build that supports direct updates and has a lower version number. Use the stable release for the end-to-end check. Daily checks ignore prereleases.

- Check for updates with Homebrew absent. Eject mounted volumes and choose **Update**. Verify that the installer and matching removal package are saved together.
- Confirm that cancelling before **Continue** leaves the active installation and service intact. Test the handoff to macOS Installer separately, including service setup after relaunch.
- Use test fixtures to check rejection of a changed archive, mismatched tag contents and damaged dependencies. Keep published release files unchanged.

## Verification completed locally

Version 1.2.3 was built from a clean source archive on an Apple silicon Mac. The run downloaded and verified the 30 pinned external inputs. It covered the local app signatures, service policy, installer contents and simulated installation, upgrade and removal. The AppKit tests exercised 155 messages and two usage descriptions per locale, both language menus, number formatting, the unversioned title and 400 simulated window states across 16 languages. The installer has 48 localized HTML pages. The development Mac received an app-only update. These checks did not write to a physical disk or repeat the clean macOS VM installation.

For the 1.2.2 Homebrew test, a clean macOS 27.3 VM with Apple's command line tools built the formula from a local tap. Repeat this test for each public candidate before describing it as verified on a clean Mac. GitHub-hosted CI and private local test packages are separate from the source distribution.

For 1.2.2 on Apple silicon with macOS 27.2.1, the build used the pinned vendor package and 28 Alpine packages, verified the Zig wheel, compiled both drivers without an earlier app and passed strict code integrity checks. The offline suite exercised service identity, account restrictions, the first-run decision flow, 156 messages plus two permission descriptions per language, and UI layouts in five languages. macOS Installer listed the expected components. Script tests simulated installation, a repeat installation, removal and negative cases in a temporary directory. They ran without administrative privileges.

On a fresh macOS 27.3 (26C62) VM with UID 501, the 1.2.1 package installed with the system installer. Enabling the extension alone left the container absent. Opening MountPoint initialized it and exited the companion. Confirming the prefilled socket folder in the macOS panel created a private directory with mode 0700. The connection check passed again after a relaunch, repeat installation and reboot. A separately opened copy of FUSE-T retained its process ID. Removal preserved FUSE-T. These checks used a local package and manual mode. Gatekeeper rejected the unsigned package during installer assessment.

The **1.2.0** image suite used the existing signed FUSE-T extension on the development Mac. Two NTFS runs verified 32 MiB transfers, small files, unmount and native readback. The six guest formats passed read/write and read-only tests. The image suite does not exercise privileged access to physical devices.

## Reproducing the first-run test

1. Start a clean, disposable Apple silicon macOS VM with no host volumes or shared folders. Sign in to a new test account and install the local test package. Keep physical storage disconnected.
2. Enable the FSKit module in File System Extensions without opening the FUSE-T app. Confirm that `~/Library/Group Containers/6DY7Z4SVDZ.org.fuset.fskit-srv` is absent. If macOS already created it, record that separately.
3. Open only MountPoint. If prompted, confirm creation of the prefilled `s` directory in the FUSE-T container. Before using the command line diagnostic, check for a new container and a user-owned `s` directory with mode 0700. The diagnostic can create the directory itself, which would invalidate the first-run observation.
4. Run `/Applications/MountPoint.app/Contents/MacOS/MountPoint --check-fskit` and check for `FSKit socket OK`. Reopen MountPoint and verify that the directory is reused. Test again after restarting the guest.
5. Repeat from a clean snapshot with the FSKit module initially disabled. Check that background launch and interactive setup leave the companion closed while the module is disabled. Enable the module, then press **Check again**. Confirm that the assistant initializes the container. Avoid granting broad access to the app.

## Update or remove

Eject volumes and wait for completion. For updates from 1.2.0, choose **Prepare for update** in the menu bar. Run the next installer as the same signed-in user. Reopen the app, register the service and review approvals again. For removal, use **Prepare for removal**, then run the removal package from the same build. This keeps the shared FUSE-T app, user preferences and volume rules.

Earlier development copies may live under the user’s Applications folder and use a different service registration. Keep a backup. Do not install over a running development copy. An earlier service must be unregistered using that build before migration. Migration from 1.1.0 has not been tested on a production Mac.

## Required before a public installer release

- [ ] Review [third-party obligations](../THIRD_PARTY.md) and package the required sources.
- [ ] Test first install, permissions, denial and recovery on a clean Apple silicon Mac. Include a user with a UID other than 501. Check a preinstalled compatible module and rejection of an incompatible one.
- [ ] Verify login, reboot, account switching, manual mode, passwordless mounting, Finder eject, upgrade, removal and reinstall on backed-up test media. Test macOS 26 and the latest supported release.
- [ ] Verify the GitHub Actions build on a [macOS arm64 runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). The workflow never publishes artifacts.
- [ ] Build with both Developer ID identities in a new checkout. Complete [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), staple the tickets and test Gatekeeper after downloading the final packages.

```sh
export APP_IDENTITY='Developer ID Application: YOUR NAME (TEAMID)'
export PKG_IDENTITY='Developer ID Installer: YOUR NAME (TEAMID)'
MODE=release bash scripts/build.sh
```

Review the signed packages first. The next command submits the two release packages to Apple and requires a preconfigured local Keychain profile. Run it only when authorized to submit.

```sh
NOTARY_PROFILE='YOUR_KEYCHAIN_PROFILE' bash scripts/notarize.sh
```

Publish only the reviewed installers, corresponding source materials and final SHA256SUMS after all checks pass. Do not publish build logs, credentials, scratch folders or the entire out directory.
