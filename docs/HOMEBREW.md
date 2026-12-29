# Homebrew distribution

MountPoint builds on Apple silicon with macOS 26 or later. The MountPoint repository hosts the source and release assets. The separate `homebrew-mountpoint` repository contains the formula, README and license. Homebrew downloads the versioned ZIP attached to the release and checks the SHA-256 in the formula before building locally.

## Choose an update method

MountPoint 1.6.0 and later offer [direct updates](1.6.0.md) alongside **Update with Homebrew**. Direct updates keep their own installer and matching removal package in `~/Library/Application Support/MountPoint/Updates`. The Homebrew launcher can only remove an app that matches its own build. If you switch methods, keep the uninstaller from the build you actually install.

## Prepare a new release

1. Start from a clean checkout of the exact commit to tag. Confirm the new version in `src/Info.plist`. Run `python3 scripts/check-source.py` to check the Git index, documentation links and vendored sources. Keep build outputs and private configuration outside the index.
2. Use two new directories outside the checkout. The following commands work offline. Substitute your GitHub account for `YOUR_GITHUB_NAME`.

```sh
python3 scripts/make-tap.py ../new-tap --owner YOUR_GITHUB_NAME --release-dir ../release
(cd ../release && shasum -a 256 -c SHA256SUMS)
ruby -c ../new-tap/Formula/mountpoint.rb
```

3. Tag the reviewed commit as `vX.Y.Z`. Upload the two files in `../release` to that GitHub release. The formula uses the attached `MountPoint-X.Y.Z-source.zip`. GitHub's automatic archives have different checksums. Keep published tags and files unchanged.
4. Once the assets are publicly accessible, run `bash scripts/verify-tap.sh YOUR_GITHUB_NAME ../new-tap .` from the tagged checkout. This checks the release checksum, each file and mode against Git, and the generated tap against the candidate. Test the candidate before updating the public tap.

## Test a local tap against the public assets

On a disposable Mac with Homebrew, initialize and commit the generated tap in a temporary Git repository. Keep real storage disconnected.

```sh
brew tap mpqa/mountpoint "file:///absolute/path/to/homebrew-mountpoint"
# If brew requires explicit trust, inspect the tap before approving the formula.
brew trust --formula mpqa/mountpoint/mountpoint
brew install mpqa/mountpoint/mountpoint
brew test mpqa/mountpoint/mountpoint
mountpoint-setup verify
mountpoint-setup install
```

Complete Apple's Installer while logged in to the intended account. Open MountPoint, enable the FSKit extension and follow the assistant. Check permissions, restart, test removal and verify that the shared FUSE-T component remains. Run `mountpoint-setup remove` and complete removal before `brew uninstall mpqa/mountpoint/mountpoint`. Finish with `brew untap mpqa/mountpoint`.

## Publish the formula or update it for an existing release

Copy only `Formula/mountpoint.rb`, `README.md` and `LICENSE` into the existing tap repository. Commit the changes there. Preserve the tap history. Users can follow the installation instructions in its README.

When the packaging scripts have changed since a release, use a separate clean checkout of that tag and the exact ZIP from the release. For example, to reproduce the tap for 1.2.3 from the current packaging scripts, run these commands from the MountPoint repository.

```sh
git worktree add --detach ../tag-1.2.3 v1.2.3
python3 scripts/make-tap.py ../new-tap --owner NeverStock \
  --source-dir ../tag-1.2.3 --archive ../release/MountPoint-1.2.3-source.zip
bash scripts/verify-tap.sh NeverStock ../new-tap ../tag-1.2.3
```

The generator checks the ZIP against the tagged files before using its digest. This preserves the checksum of the published asset even when the default branch has moved on.

## How the build works

Homebrew downloads FUSE-T, a Zig wheel and every Alpine package using individual SHA-256 values. The build stages these inputs in its own workspace. The source script checks each digest again, with downloads disabled in the Homebrew path. The compiler uses Apple's command line tools. No driver registration, application launch, mount or privileged install takes place in the formula.

Inside the Homebrew sandbox, the package test reads both embedded Distribution files and checks their choices against the actual payloads. The full source suite also queries macOS Installer outside the sandbox.

The formula compiles the app and both backends, runs the directory and package checks, then stores the locally built installer, uninstaller, metadata and launcher in the Cellar. Run `bash scripts/build.sh` in a separate clean checkout for additional interactive UI and process checks. `brew test` checks the installed launcher and package digests without mounting or installing anything.

The launcher opens macOS Installer with the selected local file. The installer rechecks the console account and app integrity. The drive access helper is optional at runtime. It is never loaded by Homebrew. Keep the original removal package before upgrading or removing the formula. Each uninstaller checks the exact application and helper from its own build.

Review [third-party notices](../THIRD_PARTY.md) before any distribution. This tap does not publish a bottle. Do not upload the generated PKGs, a Cellar backup, temporary build directories, or service account records.

See [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap) and [installation requirements](https://docs.brew.sh/Installation).

## Verify the published tap

Manually run the **Homebrew installation** workflow on main after updating the tap. The job uses an ephemeral GitHub-hosted arm64 Mac. It checks the published assets against the tag, regenerates the tap with the current packaging scripts, then installs and tests the formula. It runs the paired installers and checks a background launch with manual mode. It does not approve FSKit, register the service, attach external media or publish packages. Test the interactive setup separately.
