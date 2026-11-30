#!/bin/sh
# Build a Debian package from the relocatable release tree.
set -eu
cd "$(dirname "$0")/.."
version="${STARKAD_VERSION:-$(./starkad --version)}"
: "${SOURCE_DATE_EPOCH:=$(git log -1 --format=%ct 2>/dev/null || date +%s)}"
export SOURCE_DATE_EPOCH
deb_version="$(printf '%s' "$version" | sed 's/-\(alpha\|beta\|rc\)/~\1/')"
machine="$(uname -m)"
case "$machine" in
  x86_64|amd64) debarch="amd64" ;;
  aarch64|arm64) debarch="arm64" ;;
  i?86) debarch="i386" ;;
  *) echo "unsupported Debian architecture: $machine" >&2; exit 1 ;;
esac
out="dist/starkad_${version}_${debarch}.deb"

archive="$(SKIP_BUILD=1 sh scripts/package.sh | sed -n 's/^package: //p' | tail -1)"
[ -n "$archive" ] && [ -f "$archive" ] || { echo "release tarball was not produced" >&2; exit 1; }

tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-deb.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
tar -xzf "$archive" -C "$tmp"
pkg="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)"
root="$tmp/deb"

install -d "$root/DEBIAN" \
  "$root/usr/bin" "$root/usr/share/applications" \
  "$root/usr/share/icons/hicolor/64x64/apps" \
  "$root/usr/share/icons/hicolor/scalable/apps" \
  "$root/usr/lib/udev/rules.d" "$root/usr/share/doc/starkad"

install -m 755 "$pkg/bin/starkad" "$root/usr/bin/starkad"
cp -a "$pkg/share/starkad" "$root/usr/share/"
install -m 644 "$pkg/udev/70-starkad.rules" "$root/usr/lib/udev/rules.d/70-starkad.rules"
install -m 644 "$pkg/share/icons/hicolor/64x64/apps/starkad.png" "$root/usr/share/icons/hicolor/64x64/apps/starkad.png"
install -m 644 "$pkg/share/icons/hicolor/scalable/apps/starkad.svg" "$root/usr/share/icons/hicolor/scalable/apps/starkad.svg"
install -m 644 LICENSE "$root/usr/share/doc/starkad/copyright"
install -m 644 THIRD_PARTY.md "$root/usr/share/doc/starkad/THIRD_PARTY.md"

cat > "$root/usr/share/applications/starkad.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Starkad
Comment=Native Stream Deck controller and editor
Exec=/usr/bin/starkad
Icon=starkad
StartupWMClass=starkad
Terminal=false
Categories=Utility;Accessibility;
EOF

cat > "$root/DEBIAN/control" <<EOF
Package: starkad
Version: $deb_version
Section: utils
Priority: optional
Architecture: $debarch
Maintainer: syzygyhack <syzygyhack@users.noreply.github.com>
Installed-Size: $(find "$root" -type f -printf '%s\n' | awk '{ s += $1 } END { print int((s + 1023) / 1024) }')
Depends: libsdl2-2.0-0, libx11-6, libxtst6, libxss1, libpulse0, libdbus-1-3, libasound2t64, libxkbcommon0, python3
Recommends: nodejs, npm, ffmpeg, ydotool, python3-gi, gir1.2-webkit2-4.1
Homepage: https://github.com/syzygyhack/starkad
Description: Native Linux Stream Deck controller and editor
 Starkad drives Elgato Stream Deck hardware directly over hidraw, without
 Electron. It provides a configurable key grid, profiles, pages, actions,
 automation, screensavers and native plus Elgato Node plugins.
EOF

cat > "$root/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if command -v udevadm >/dev/null 2>&1; then
  udevadm control --reload-rules >/dev/null 2>&1 || true
  udevadm trigger --subsystem-match=hidraw >/dev/null 2>&1 || true
fi
exit 0
EOF

cat > "$root/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
if command -v udevadm >/dev/null 2>&1; then
  udevadm control --reload-rules >/dev/null 2>&1 || true
fi
exit 0
EOF

chmod 755 "$root/DEBIAN/postinst" "$root/DEBIAN/postrm"
mkdir -p dist
dpkg-deb --root-owner-group --build "$root" "$out"
printf 'package: %s\n' "$out"
