#!/bin/sh
# Grant the active desktop user access to Elgato Stream Deck hidraw nodes.
set -e
rule_dir="${UDEV_RULE_DIR:-/etc/udev/rules.d}"
src="$(dirname "$0")/../udev/70-starkad.rules"
if [ ! -f "$src" ]; then
  echo "missing $src" >&2
  exit 1
fi
echo "installing $src -> $rule_dir/70-starkad.rules (sudo)"
sudo cp "$src" "$rule_dir/70-starkad.rules"
sudo udevadm control --reload-rules
sudo udevadm trigger
echo "Done. Unplug and replug the Stream Deck."
