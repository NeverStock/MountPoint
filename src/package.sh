#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Standard mode creates an offline local test pair. Release mode requires both
# Developer ID certificates. Nothing here installs or registers any service.
set -euo pipefail
cd "$(dirname "$0")"
umask 022
build=${1:?absolute build directory}
[[ "$build" == /* && $EUID -ne 0 && -d "$build/MountPoint.app" ]]
: "${FT_APP:?set FT_APP to the verified FSKit application from FUSE-T 1.2.9}"
job=local.mountpoint.sdaccess
tmp=$(mktemp -d "$build/pack.XXXXXXXX")
root="$tmp/main"; pkg="$tmp/packages"; resources="$tmp/resources"
mkdir -p "$root/Applications" "$root/Library/PrivilegedHelperTools" "$tmp/module/Applications" "$pkg" "$resources" "$tmp"/{scripts,module-scripts,remove-scripts}
app="$root/Applications/MountPoint.app"
cs="$app/Contents"
helper="$root/Library/PrivilegedHelperTools/$job"
ditto --norsrc --noextattr "$build/MountPoint.app" "$app"
chmod -R a+rX,go-w "$app"
codesign --verify --deep --strict "$app"
cmp "$job.v122.plist" "$cs/Library/LaunchDaemons/$job.v122.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$cs/Info.plist")
[[ $version = 1.6.0 ]]
label="-$version-arm64-LOCAL"
sign=(-s - --timestamp=none)
product=(--resources "$resources")
if [[ ${MODE:-local} == release ]];then
  [[ ${APP_IDENTITY:?} == "Developer ID Application: "* && ${PKG_IDENTITY:?} == "Developer ID Installer: "* ]]
  sign=(-s "$APP_IDENTITY" --timestamp)
  product+=(--sign "$PKG_IDENTITY" --timestamp)
  label="-$version-arm64"
  for name in BridgeEngine FinderVolume;do codesign -f "${sign[@]}" --options runtime "$cs/Helpers/$name";done
  codesign -f "${sign[@]}" --options runtime --entitlements Linux/vm.plist "$cs/Helpers/LinuxVolume"
  for name in FormatVolume JournalVolume;do codesign -f "${sign[@]}" --options runtime --entitlements Linux/vm.plist "$cs/Helpers/$name";done
  codesign -f "${sign[@]}" --options runtime "$cs/Helpers/MountPointWindow.app"
  codesign -f "${sign[@]}" --options runtime "$app"
  codesign --verify --deep --strict -R='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
else
  [[ ${MODE:-local} == local ]]
fi
cdhash() {
    local hash
    hash=$(codesign -dv --verbose=4 "$1" 2>&1 | awk -F= '/^CDHash=/{print $2}')
    [[ "$hash" =~ ^[0-9a-f]{40}$ ]]
    codesign --verify --strict -R="cdhash H\"$hash\"" "$1"
    codesign -dvv "$1" 2>&1 | grep 'flags=.*runtime' >/dev/null
    printf '%s' "$hash"
}
nt=$(cdhash "$cs/Helpers/BridgeEngine")
vm=$(cdhash "$cs/Helpers/LinuxVolume")
apphash=$(cdhash "$app")
[[ "$nt" != "$vm" ]]
cat > "$tmp/Enrolled.h" <<HEADER
#define NT_REQUIREMENT "cdhash H\\"$nt\\""
#define VM_REQUIREMENT "cdhash H\\"$vm\\""
#define CLIENT_REQUIREMENT "(" NT_REQUIREMENT ") or (" VM_REQUIREMENT ")"
HEADER
clang -target arm64-apple-macosx26.0 -O2 -Wall -Werror -std=gnu11 -fblocks -framework CoreFoundation -framework DiskArbitration -framework IOKit -framework Security -I"$tmp" SDPolicy.c -o "$helper"
chmod 755 "$helper"
codesign -f "${sign[@]}" --options runtime --identifier "$job" "$helper"
codesign --verify --strict "$helper"
digest=$(shasum -a 256 "$helper" | cut -d' ' -f1)
script() {
    cat installer/common.sh "installer/$1" | sed -e "s/@HASH@/$digest/g" -e "s/@APPHASH@/$apphash/g" > "$2"
    /bin/sh -n "$2"
    chmod 755 "$2"
}
script preinstall "$tmp/scripts/preinstall"
script postinstall "$tmp/scripts/postinstall"
script remove "$tmp/remove-scripts/postinstall"
install -m 755 installer/module "$tmp/module-scripts/preinstall"
codesign --verify --strict --deep -R='anchor apple generic and identifier "org.fuset.fskit-srv" and certificate leaf[subject.OU] = "6DY7Z4SVDZ"' "$FT_APP"
codesign --verify --strict -R='anchor apple generic and identifier "org.fuset.fskit-srv.module" and certificate leaf[subject.OU] = "6DY7Z4SVDZ" and (cdhash H"0015bc081b9df2752e761467a43733cb0eed4a84" or cdhash H"41d108c398fd467e90d1244c8f193ba171b55b38")' "$FT_APP/Contents/Extensions/FskitSrvModule.appex"
ditto --norsrc --noextattr "$FT_APP" "$tmp/module/Applications/fuse-t.app"
chmod -R a+rX,go-w "$tmp/module"
for slot in main module; do
    scripts=scripts; id=local.mountpoint.installer
    if [[ $slot = module ]]; then scripts=module-scripts; id=local.mountpoint.fskit;fi
    python3 installer/components.py "$tmp/$slot" "$tmp/$slot.plist"
    pkgbuild --root "$tmp/$slot" --install-location / --component-plist "$tmp/$slot.plist" --identifier "$id" --version "$version" --ownership recommended --scripts "$tmp/$scripts" "$pkg/$slot.pkg"
done
pkgbuild --nopayload --scripts "$tmp/remove-scripts" --identifier local.mountpoint.remove --version "$version" "$pkg/remove.pkg"
cp "$cs/Resources/FUSE-T-LICENSE.rtf" "$resources/LICENSE.rtf"
python3 installer/materials.py "$resources"
productbuild --distribution installer/Distribution.xml --package-path "$pkg" "${product[@]}" "$tmp/MountPoint$label.pkg"
productbuild --distribution installer/Removal.xml --package-path "$pkg" "${product[@]}" "$tmp/Remove-MountPoint$label.pkg"
python3 tests/package.py "$tmp/MountPoint$label.pkg" "$tmp/Remove-MountPoint$label.pkg"
printf '%s %s\n' "$apphash" "$digest" >"$build/package-identities"
printf '%s\n' "$tmp" >"$build/installer-directory"
