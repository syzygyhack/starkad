#!/bin/sh
# Verify the relocatable alpha package has all runtime files and starts without
# the source tree or a physical deck.
set -eu
cd "$(dirname "$0")/.."
package_output="$(SKIP_BUILD=1 sh scripts/package.sh)"
archive="$(printf '%s\n' "$package_output" | sed -n 's/^package: //p' | tail -1)"
[ -n "$archive" ] && [ -f "$archive" ]
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-package-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
pkg="$tmp/$(basename "$archive" .tar.gz)"
listing="$(tar -tvzf "$archive")"
printf '%s\n' "$listing" | awk '$2 != "0/0" || substr($1,6,1) == "w" || substr($1,9,1) == "w" { bad = 1 } END { exit bad }'
tar -xzf "$archive" -C "$tmp"
[ -x "$pkg/bin/starkad" ]
[ "$("$pkg/bin/starkad" --version)" = "$(printf '%s' "$(basename "$archive" .tar.gz)" | sed 's/^starkad-//; s/-linux-.*$//')" ]
[ -f "$pkg/share/starkad/assets/fonts/Inter-Regular.ttf" ]
[ -f "$pkg/share/starkad/README.md" ]
[ -f "$pkg/share/starkad/CONTRIBUTING.md" ]
[ -f "$pkg/share/starkad/LICENSE" ]
[ -f "$pkg/THIRD_PARTY.md" ]
[ -f "$pkg/share/starkad/THIRD_PARTY.md" ]
[ -f "$pkg/share/starkad/SECURITY.md" ]
[ -f "$pkg/share/starkad/assets/fonts/OFL.txt" ]
[ -f "$pkg/share/starkad/roadmap.md" ]
[ -f "$pkg/share/starkad/docs/REFERENCE.md" ]
[ -x "$pkg/share/starkad/scripts/elgato_bridge.py" ]
[ -x "$pkg/share/starkad/scripts/starkad_inspector.py" ]
[ -f "$pkg/share/starkad/plugins/clock/manifest.json" ]
[ -f "$pkg/udev/70-starkad.rules" ]
[ -d "$pkg/share/starkad/extensions/starkad-focus@starkad" ]
[ -x "$pkg/share/starkad/scripts/install-gnome-extension.sh" ]
[ -x "$pkg/share/starkad/scripts/install-desktop.sh" ]
[ -x "$pkg/share/starkad/scripts/install-udev.sh" ]
"$pkg/bin/starkad" --help >/dev/null
XDG_DATA_HOME="$tmp/desktop" "$pkg/share/starkad/scripts/install-desktop.sh" >/dev/null
grep -q "^Exec=\"$pkg/bin/starkad\"" "$tmp/desktop/applications/starkad.desktop"
(cd "$tmp" && SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" \
  "$pkg/bin/starkad" --screenshot "$tmp/package.png" --no-device --no-tray >/dev/null)
[ -s "$tmp/package.png" ]
echo "package test: extracted tarball starts and renders"
