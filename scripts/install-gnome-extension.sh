#!/bin/sh
# Install the Starkad focus bridge for GNOME Wayland. Re-run after updating
# extension.js; log out and back in if the extension does not appear enabled.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
src="$here/extensions/starkad-focus@starkad"
dest="${XDG_DATA_HOME:-$HOME/.local/share}/gnome-shell/extensions/starkad-focus@starkad"
mkdir -p "$dest"
cp "$src/metadata.json" "$src/extension.js" "$dest/"
if command -v gnome-extensions >/dev/null 2>&1; then
    gnome-extensions enable starkad-focus@starkad 2>/dev/null || true
    echo "Installed $dest"
    echo "If focus does not update, log out and back in, then run:"
    echo "  gnome-extensions enable starkad-focus@starkad"
else
    echo "Installed $dest (gnome-extensions not found)"
fi
