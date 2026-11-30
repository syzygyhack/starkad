#!/bin/sh
# Build a relocatable alpha tarball. The extracted tree runs as-is:
#   ./starkad-<version>/bin/starkad
# No root install is required.
set -eu
version="${STARKAD_VERSION:-}"
arch="${STARKAD_ARCH:-$(uname -m 2>/dev/null || echo unknown)}"
root="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$root"

if [ "${SKIP_BUILD:-0}" != "1" ]; then
  ./build.sh
fi
if [ -z "$version" ]; then
  version="$(./starkad --version)"
fi
: "${SOURCE_DATE_EPOCH:=$(git log -1 --format=%ct 2>/dev/null || date +%s)}"
export SOURCE_DATE_EPOCH

stage_root="$(mktemp -d "${TMPDIR:-/tmp}/starkad-package.XXXXXX")"
trap 'rm -rf "$stage_root"' EXIT HUP INT TERM
pkg="$stage_root/starkad-$version-linux-$arch"
mkdir -p "$pkg/bin" "$pkg/share/starkad" \
  "$pkg/share/icons/hicolor/64x64/apps" \
  "$pkg/share/icons/hicolor/scalable/apps" "$pkg/udev"

install -m 755 starkad "$pkg/bin/starkad"
# Ship only tracked release inputs, never stray local plugins, secrets or assets.
git ls-files -z -- assets plugins docs extensions > "$stage_root/release-files"
tar --null -T "$stage_root/release-files" -cf "$stage_root/release-inputs.tar"
tar -xf "$stage_root/release-inputs.tar" -C "$pkg/share/starkad"
find "$pkg/share/starkad/plugins" -type d -name __pycache__ -prune -exec rm -rf {} +
find "$pkg/share/starkad/plugins" -name '*.pyc' -delete
install -m 644 roadmap.md "$pkg/share/starkad/roadmap.md"
install -m 644 README.md "$pkg/share/starkad/README.md"
install -m 644 CONTRIBUTING.md "$pkg/share/starkad/CONTRIBUTING.md"
install -m 644 LICENSE "$pkg/LICENSE"
install -m 644 THIRD_PARTY.md "$pkg/THIRD_PARTY.md"
install -m 644 LICENSE "$pkg/share/starkad/LICENSE"
install -m 644 THIRD_PARTY.md "$pkg/share/starkad/THIRD_PARTY.md"
install -m 644 SECURITY.md "$pkg/share/starkad/SECURITY.md"
install -d "$pkg/share/starkad/scripts"
install -m 755 scripts/elgato_bridge.py "$pkg/share/starkad/scripts/elgato_bridge.py"
install -m 755 scripts/starkad_inspector.py "$pkg/share/starkad/scripts/starkad_inspector.py"
install -m 755 scripts/starkad_tray.py "$pkg/share/starkad/scripts/starkad_tray.py"
install -m 755 scripts/starkad_focus_bridge.py "$pkg/share/starkad/scripts/starkad_focus_bridge.py"
install -m 755 scripts/install-gnome-extension.sh "$pkg/share/starkad/scripts/install-gnome-extension.sh"
install -m 755 scripts/install-kwin-focus.sh "$pkg/share/starkad/scripts/install-kwin-focus.sh"
install -m 755 scripts/install-desktop.sh "$pkg/share/starkad/scripts/install-desktop.sh"
install -m 755 scripts/install-udev.sh "$pkg/share/starkad/scripts/install-udev.sh"
install -m 644 assets/starkad-tray.png "$pkg/share/icons/hicolor/64x64/apps/starkad.png"
install -m 644 assets/starkad-tray.svg "$pkg/share/icons/hicolor/scalable/apps/starkad.svg"
install -m 644 udev/70-starkad.rules "$pkg/udev/70-starkad.rules"

cat > "$pkg/ALPHA-README.txt" <<EOF
Starkad $version — Linux $arch alpha
=====================================

Run without installing:
  ./bin/starkad

Requirements: SDL2, X11, XTest, XScreenSaver, PulseAudio, D-Bus, ALSA,
libxkbcommon and Python 3.
On Debian/Ubuntu:
  sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 libpulse0 \
    libdbus-1-3 libasound2t64 libxkbcommon0 python3

Deck permissions:
  sudo cp udev/70-starkad.rules /etc/udev/rules.d/
  sudo udevadm control --reload-rules && sudo udevadm trigger
  Then unplug and replug the Stream Deck.

The app stores configuration in \$XDG_CONFIG_HOME/starkad/config.json.
Use --no-device for an editor-only run, and --help for all options.

Report issues with:
  - Debian version, GNOME version, X11 or Wayland
  - Stream Deck model and firmware
  - exact command and terminal output
  - ~/.cache/starkad logs and a minimal config excerpt with secrets removed
EOF

# Normalize the staged tree before archiving. Never ship builder ownership or
# group-writable files: a privileged extraction must not leave a tree another
# local account can rewrite.
find "$pkg" -type d -exec chmod 755 {} +
find "$pkg" -type f -perm -u+x -exec chmod 755 {} +
find "$pkg" -type f ! -perm -u+x -exec chmod 644 {} +

mkdir -p "$root/dist"
out="$root/dist/starkad-$version-linux-$arch.tar.gz"
tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  -C "$stage_root" -czf "$out" "starkad-$version-linux-$arch"
printf 'package: %s\n' "$out"
