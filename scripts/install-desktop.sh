#!/bin/sh
# Install a desktop entry for a relocatable Starkad tree.
# Works from a package root (bin/starkad) or an installed prefix.
set -eu
here="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
root="$(CDPATH= cd -- "$here/../../.." && pwd)"
bin="${STARKAD_BIN:-$root/bin/starkad}"
if [ ! -x "$bin" ]; then
  bin="$(command -v starkad || true)"
fi
if [ -z "$bin" ] || [ ! -x "$bin" ]; then
  echo "starkad binary not found; set STARKAD_BIN or install it on PATH" >&2
  exit 1
fi

data="${XDG_DATA_HOME:-$HOME/.local/share}"
apps="$data/applications"
icons="$data/icons/hicolor"
mkdir -p "$apps" "$icons/64x64/apps" "$icons/scalable/apps"
if [ -f "$root/share/icons/hicolor/64x64/apps/starkad.png" ]; then
  install -m 644 "$root/share/icons/hicolor/64x64/apps/starkad.png" "$icons/64x64/apps/starkad.png"
fi
if [ -f "$root/share/icons/hicolor/scalable/apps/starkad.svg" ]; then
  install -m 644 "$root/share/icons/hicolor/scalable/apps/starkad.svg" "$icons/scalable/apps/starkad.svg"
fi

escaped="$(python3 -c 'import sys; s=sys.argv[1]; print(s.replace("\\", "\\\\").replace(chr(34), "\\"+chr(34)).replace("$", "\\$").replace("`", "\\`"))' "$bin")"
cat > "$apps/starkad.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Starkad
Comment=Stream Deck controller and editor
Exec="$escaped" --log-file "$HOME/.cache/starkad/starkad.log"
Icon=starkad
StartupWMClass=starkad
Terminal=false
Categories=Utility;
EOF

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$apps" >/dev/null 2>&1 || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f -t "$icons" >/dev/null 2>&1 || true
fi
echo "installed $apps/starkad.desktop"
