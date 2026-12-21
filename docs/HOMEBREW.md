# From a checkout to a Homebrew tap

MountPoint builds on Apple silicon with macOS 26 or newer. The public distribution model uses two source repositories. The first holds this project. The second, named `homebrew-mountpoint`, holds a custom formula, the compressed source tree, a checksum, documentation and the license. Neither needs a prebuilt MountPoint package or a developer certificate.

## Check a source snapshot

Run **python3 scripts/check-source.py** at the root of a reviewed Git checkout. It checks the files in the index, local documentation links and the contents and checksums of the two vendor archives. The README examples for the first publication use the same owner as the generated tap. Replace the account marker in the project README and release notes before generating the final archive. Keep the template tokens in the tap generator inputs.

## Prepare a release locally

1. Review and stage the public source files. Use a clean Git checkout and check `git ls-files`. Keep private configuration and generated output outside the index.
2. Generate a new directory with `python3 scripts/make-tap.py ../homebrew-mountpoint --owner YOUR_GITHUB_NAME`. Omitting the owner leaves `OWNER` in the homepage and documentation for local testing. Pass a new destination each time. The command makes no network requests.
3. Verify the archive with `(cd ../homebrew-mountpoint && shasum -a 256 -c SHA256SUMS)`. Compare the archive with your reviewed source, inspect the Ruby file, then initialize a separate Git repository at the generated directory. Commit its contents at the repository root.
4. Test on a disposable Mac with Homebrew installed. Before publishing, point the test tap at the absolute path of the local Git repository. Keep real storage disconnected.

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

## Public installation after publishing

Use the generated tap's README. Replace the placeholder with the actual GitHub account before sharing. The tap repository must be named `homebrew-mountpoint`. Its formula loads a checksummed archive from its own checkout, so it does not require a second download from a private URL. For a new version, regenerate the tap from the reviewed source and update the archive, SHA-256 and formula together. Do not change published source under an existing version.

## How the build works

Homebrew downloads FUSE-T, a Zig wheel and every Alpine package using individual SHA-256 values. The build stages these inputs in its own workspace. The source script checks each digest again, with downloads disabled in the Homebrew path. The compiler uses Apple's command line tools. No driver registration, application launch, mount or privileged install takes place in the formula.

Inside the Homebrew sandbox, the package test reads both embedded Distribution files and checks their choices against the actual payloads. The full source suite also queries macOS Installer outside the sandbox.

The formula compiles the app and both backends, runs the directory and package checks, then stores the locally built installer, uninstaller, metadata and launcher in the Cellar. Run `bash scripts/build.sh` in a separate clean checkout for additional interactive UI and process checks. `brew test` checks the installed launcher and package digests without mounting or installing anything.

The launcher opens macOS Installer with the selected local file. The installer rechecks the console account and app integrity. The drive access helper is optional at runtime. It is never loaded by Homebrew. Keep the original removal package before upgrading or removing the formula. Each uninstaller checks the exact application and helper from its own build.

Review [third-party notices](../THIRD_PARTY.md) before any distribution. This tap does not publish a bottle. Do not upload the generated PKGs, a Cellar backup, temporary build directories, or service account records.

See [Homebrew taps](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap) and [installation requirements](https://docs.brew.sh/Installation).

## Verify the published tap

Manually run the **Homebrew installation** workflow on main after updating the tap. The job uses an ephemeral GitHub-hosted arm64 Mac. It compares the formula and checksum against a tap regenerated from this checkout, then installs and tests the formula. It runs the paired installers and checks a background launch with manual mode. It does not approve FSKit, register the service, attach external media or publish packages. Test the interactive setup separately.
