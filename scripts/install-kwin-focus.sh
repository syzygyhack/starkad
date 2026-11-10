#!/bin/sh
# Install the KWin focus bridge and its D-Bus helper for Starkad.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
scripts="$HOME/.local/share/kwin/scripts/starkad-focus"
bin="$HOME/.local/bin"
mkdir -p "$scripts/contents/code" "$bin" "$HOME/.config/autostart"
cp "$here/extensions/starkad-kwin-focus/metadata.json" "$scripts/metadata.json"
cp "$here/extensions/starkad-kwin-focus/contents/code/main.js" "$scripts/contents/code/main.js"
cp "$here/scripts/starkad_focus_bridge.py" "$bin/starkad-focus-bridge"
chmod +x "$bin/starkad-focus-bridge"

cat > "$HOME/.config/autostart/starkad-focus-bridge.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Starkad Focus Bridge
Comment=KWin focus bridge for Starkad
Exec=python3 $bin/starkad-focus-bridge
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF

if command -v kwriteconfig6 >/dev/null 2>&1; then
    kwriteconfig6 --file kwinrc --group Plugins --key starkad-focusEnabled true
    command -v qdbus6 >/dev/null 2>&1 && qdbus6 org.kde.KWin /KWin reconfigure || true
elif command -v kwriteconfig5 >/dev/null 2>&1; then
    kwriteconfig5 --file kwinrc --group Plugins --key starkad-focusEnabled true
    command -v qdbus >/dev/null 2>&1 && qdbus org.kde.KWin /KWin reconfigure || true
else
    echo "kwriteconfig not found; enable 'Starkad Focus' in System Settings > KWin Scripts."
fi

echo "Installed KWin script and $bin/starkad-focus-bridge"
echo "Start it now with: $bin/starkad-focus-bridge &"
echo "It will start automatically at the next login."
