#!/bin/sh
# Install Starkad into a user prefix (default ~/.local) and apply the udev rule.
set -eu
prefix="${PREFIX:-$HOME/.local}"
root="$(cd "$(dirname "$0")/.." && pwd)"
with_udev="${STARKAD_INSTALL_UDEV:-0}"
case "${1:-}" in
  --no-udev) with_udev=0 ;;
  --with-udev) with_udev=1 ;;
  --help|-h)
    echo "usage: [PREFIX=...] sh scripts/install.sh [--no-udev|--with-udev]"
    exit 0
    ;;
  "") ;;
  *) echo "unknown option: $1" >&2; exit 2 ;;
esac
bin="$prefix/bin/starkad"
share="$prefix/share/starkad"

if [ ! -x "$root/starkad" ]; then
  echo "building..."
  (cd "$root" && ./build.sh)
fi

install -d "$prefix/bin" "$share/assets" "$share/plugins" "$prefix/share/applications" "$prefix/share/icons/hicolor/64x64/apps" "$prefix/share/icons/hicolor/scalable/apps"
install -m 755 "$root/starkad" "$bin"
cp -r "$root/assets/." "$share/assets/"
for src_plugin in "$root"/plugins/*; do
  [ -e "$src_plugin" ] || continue
  dest_plugin="$share/plugins/$(basename "$src_plugin")"
  if [ ! -e "$dest_plugin" ]; then
    cp -r "$src_plugin" "$dest_plugin"
  fi
done
find "$share/plugins" -type d -name __pycache__ -prune -exec rm -rf {} +
find "$share/plugins" -name '*.pyc' -delete
install -d "$share/extensions"
cp -r "$root/extensions/." "$share/extensions/"
install -m 644 "$root/README.md" "$share/README.md"
install -m 644 "$root/LICENSE" "$share/LICENSE"
install -m 644 "$root/THIRD_PARTY.md" "$share/THIRD_PARTY.md"
install -m 644 "$root/roadmap.md" "$share/roadmap.md"
install -d "$share/docs"
cp "$root/docs/"*.md "$share/docs/"
rm -f "$share/docs-plugin-protocol.md" "$share/docs-ALPHA.md"
install -d "$share/scripts"
install -m 755 "$root/scripts/elgato_bridge.py" "$share/scripts/elgato_bridge.py"
install -m 755 "$root/scripts/starkad_inspector.py" "$share/scripts/starkad_inspector.py"
install -m 755 "$root/scripts/starkad_tray.py" "$share/scripts/starkad_tray.py"
install -m 755 "$root/scripts/starkad_focus_bridge.py" "$share/scripts/starkad_focus_bridge.py"
install -m 755 "$root/scripts/install-gnome-extension.sh" "$share/scripts/install-gnome-extension.sh"
install -m 755 "$root/scripts/install-kwin-focus.sh" "$share/scripts/install-kwin-focus.sh"
install -m 755 "$root/scripts/install-desktop.sh" "$share/scripts/install-desktop.sh"
install -m 644 "$root/assets/starkad-tray.png" "$prefix/share/icons/hicolor/64x64/apps/starkad.png"
install -m 644 "$root/assets/starkad-tray.svg" "$prefix/share/icons/hicolor/scalable/apps/starkad.svg"

cat > "$prefix/share/applications/starkad.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Starkad
Comment=Stream Deck controller and editor
Exec="$bin" --log-file "$HOME/.cache/starkad/starkad.log"
Icon=starkad
StartupWMClass=starkad
Terminal=false
Categories=Utility;
EOF

if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "$prefix/share/icons/hicolor" >/dev/null 2>&1 || true
fi

echo "installed $bin"
echo "assets: $share/assets"
echo "plugins: $share/plugins"

if [ -f "$root/udev/70-starkad.rules" ]; then
  if [ "$with_udev" = "0" ]; then
    echo "udev rule skipped; run: sh $root/scripts/install-udev.sh"
  else
    sh "$root/scripts/install-udev.sh" || echo "udev rule not installed; run: sh $root/scripts/install-udev.sh"
  fi
fi
