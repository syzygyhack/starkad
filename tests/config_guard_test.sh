#!/bin/sh
# A rejected config must never be replaced by the diagnostic/default startup path.
set -eu
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-config-guard.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/config/starkad" "$tmp/cache" "$tmp/data"
cfg="$tmp/config/starkad/config.json"
printf '{"version":1,"profiles":[]}\n' > "$cfg"
before="$(sha256sum "$cfg" | cut -d' ' -f1)"
set +e
XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" XDG_DATA_HOME="$tmp/data" \
  SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software \
  timeout 3 ./starkad --no-device --no-tray >"$tmp/run.log" 2>&1
rc=$?
set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { echo "editor failed unexpectedly: $rc" >&2; exit 1; }
after="$(sha256sum "$cfg" | cut -d' ' -f1)"
[ "$before" = "$after" ] || { echo "damaged config was overwritten" >&2; exit 1; }
find "$tmp/config/starkad" -name 'config.json.invalid.*' | grep -q .
echo "config guard test: rejected config preserved and backed up"
