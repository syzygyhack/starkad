#!/bin/sh
# Verify the relocatable beta package has all runtime files and starts without
# the source tree or a physical deck.
set -eu
cd "$(dirname "$0")/.."
SKIP_BUILD=1 sh scripts/package.sh >/dev/null
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-package-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
arch="$(uname -m)"
archive="$(ls -1 dist/starkad-*-linux-"$arch".tar.gz | sort | tail -1)"
pkg="$tmp/$(basename "$archive" .tar.gz)"
tar -xzf "$archive" -C "$tmp"
[ -x "$pkg/bin/starkad" ]
[ -f "$pkg/share/starkad/assets/fonts/Inter-Regular.ttf" ]
[ -f "$pkg/share/starkad/README.md" ]
[ -f "$pkg/share/starkad/roadmap.md" ]
[ -f "$pkg/share/starkad/docs/plugin-protocol.md" ]
[ -x "$pkg/share/starkad/scripts/elgato_bridge.py" ]
[ -f "$pkg/share/starkad/plugins/clock/manifest.json" ]
[ -f "$pkg/udev/70-starkad.rules" ]
[ -d "$pkg/share/starkad/extensions/starkad-focus@starkad" ]
[ -x "$pkg/share/starkad/scripts/install-gnome-extension.sh" ]
[ -x "$pkg/share/starkad/scripts/install-desktop.sh" ]
"$pkg/bin/starkad" --help >/dev/null
XDG_DATA_HOME="$tmp/desktop" "$pkg/share/starkad/scripts/install-desktop.sh" >/dev/null
grep -q "^Exec=\"$pkg/bin/starkad\"" "$tmp/desktop/applications/starkad.desktop"
(cd "$tmp" && SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" \
  "$pkg/bin/starkad" --screenshot "$tmp/package.png" --no-device --no-tray >/dev/null)
[ -s "$tmp/package.png" ]
echo "package test: extracted tarball starts and renders"
