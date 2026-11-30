#!/bin/sh
# Verify the Debian package has the expected metadata and install layout.
set -eu
cd "$(dirname "$0")/.."
command -v dpkg-deb >/dev/null 2>&1 || { echo "deb test: dpkg-deb not available"; exit 0; }
output="$(SKIP_BUILD=1 sh scripts/package-deb.sh)"
deb="$(printf '%s\n' "$output" | sed -n 's/^package: //p' | tail -1)"
[ -n "$deb" ] && [ -f "$deb" ]
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-deb-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
dpkg-deb --info "$deb" > "$tmp/info"
grep -q '^ Package: starkad$' "$tmp/info"
arch="$(dpkg --print-architecture 2>/dev/null || uname -m)"
case "$arch" in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; esac
grep -q "^ Architecture: $arch$" "$tmp/info"
grep -q '^ Depends: .*libsdl2-2.0-0' "$tmp/info"
dpkg-deb -x "$deb" "$tmp/root"
[ -x "$tmp/root/usr/bin/starkad" ]
[ -f "$tmp/root/usr/share/applications/starkad.desktop" ]
[ -f "$tmp/root/usr/lib/udev/rules.d/70-starkad.rules" ]
[ -f "$tmp/root/usr/share/icons/hicolor/64x64/apps/starkad.png" ]
[ -f "$tmp/root/usr/share/doc/starkad/copyright" ]
[ -x "$tmp/root/usr/share/starkad/scripts/elgato_bridge.py" ]
grep -q '^Exec=/usr/bin/starkad$' "$tmp/root/usr/share/applications/starkad.desktop"
echo "deb test: package metadata and layout passed"
