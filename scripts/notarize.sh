#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Separate, explicit submission of already signed release candidates to Apple.
set -euo pipefail
cd "$(dirname "$0")/../out/artifacts"
: "${NOTARY_PROFILE:?Set a Keychain profile configured with notarytool}"
files=(MountPoint-1.6.0-arm64.pkg Remove-MountPoint-1.6.0-arm64.pkg)
shasum -a 256 -c SHA256SUMS
for file in "${files[@]}";do
    pkgutil --check-signature "$file" | grep -F 'Developer ID Installer:' >/dev/null
done
for file in "${files[@]}"; do
    xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$file.result.plist"
    [[ $(plutil -extract status raw "$file.result.plist") == Accepted ]]
    xcrun stapler staple "$file"
    xcrun stapler validate "$file"
    spctl --assess --type install --verbose=2 "$file"
done
shasum -a 256 "${files[@]}" >SHA256SUMS
