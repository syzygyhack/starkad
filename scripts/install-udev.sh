#!/bin/sh
# Grant the active desktop user access to supported deck hidraw nodes.
set -e
rule_dir="${UDEV_RULE_DIR:-/etc/udev/rules.d}"
src="$(dirname "$0")/../udev/70-starkad.rules"
if [ ! -f "$src" ]; then
  # Extracted release trees keep udev/ at the package root, not under share/.
  src="$(dirname "$0")/../../../udev/70-starkad.rules"
fi
if [ ! -f "$src" ]; then
  echo "missing udev/70-starkad.rules" >&2
  exit 1
fi
echo "installing $src -> $rule_dir/70-starkad.rules (sudo)"
sudo cp "$src" "$rule_dir/70-starkad.rules"
sudo udevadm control --reload-rules
sudo udevadm trigger
echo "Done. Unplug and replug the Stream Deck."
