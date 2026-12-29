#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
set -eu
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
fail() { echo "MountPoint: $*" >&2; exit 1; }
[ "$3" = / ] && [ "$(id -u)" = 0 ] || fail 'Use the startup volume.'
[ "$(sysctl -n hw.optional.arm64)" = 1 ] || fail 'Apple silicon required.'
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 26 ] || fail 'macOS 26 or later required.'
job=local.mountpoint.sdaccess
dir=/Library/PrivilegedHelperTools
helper=$dir/$job
account=$helper.account
app=/Applications/MountPoint.app
ft=/Applications/fuse-t.app
missing() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
trusted() {
    [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -f '%u:%g:%Lp:%l' "$1")" = "0:0:$2:1" ]
}
for parent in /Library "$dir" /Library/LaunchDaemons; do
    if [ "$parent" != /Library ] && missing "$parent"; then continue; fi
    [ -d "$parent" ] && [ ! -L "$parent" ] && [ "$(stat -f '%u:%g' "$parent")" = '0:0' ] || fail 'Unexpected system directory.'
    case "$(stat -f %Lp "$parent")" in 755|1755) ;; *) fail 'Unsafe system directory.' ;; esac
done
[ -d /Applications ] && [ ! -L /Applications ] && [ "$(stat -f %u /Applications)" = 0 ] || fail 'Unexpected Applications folder.'
missing "/Library/LaunchDaemons/$job.v122.plist" && missing "/Library/LaunchDaemons/$job.plist" || fail 'Remove the legacy launch daemon first.'
idle() {
    missing /Volumes/MountPoint || fail 'Eject the MountPoint volume in Finder first.'
    if pgrep -x 'BridgeEngine|FinderVolume|LinuxVolume|FormatVolume|JournalVolume|MountPoint|MountPointWindow' >/dev/null; then
        fail 'Eject all MountPoint volumes, then quit MountPoint from its menu.'
    fi
}
idle
uid=$(stat -f %u /dev/console)
[ "$uid" -ge 501 ] && [ "$uid" -lt 2147483647 ] || fail 'Sign in to the destination account.'
uuid=$(dsmemberutil getuuid -u "$uid" | tr '[:lower:]' '[:upper:]')
echo "$uuid" | grep -Eq '^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$' || fail 'Unknown console user.'
if ! missing "$account"; then
    trusted "$account" 600 && printf '%s %s\n' "$uid" "$uuid" | cmp -s - "$account" || fail 'Another account owns this installation.'
fi
if ! missing "$helper"; then
    trusted "$helper" 755 && codesign --verify --strict -R='identifier "local.mountpoint.sdaccess"' "$helper" || fail 'Unrecognized helper.'
fi
if ! missing "$app"; then
    [ -d "$app" ] && [ ! -L "$app" ] && [ "$(stat -f %u "$app")" = 0 ] &&
        codesign --verify --deep --strict -R='identifier "local.mountpoint.mac"' "$app" || fail 'Unrecognized application.'
    build=$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
    [ "$build" -le 160 ] || fail 'A newer version is installed.'
fi
