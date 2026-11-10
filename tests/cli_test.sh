#!/bin/sh
# CLI contract checks: no window or deck is opened.
set -eu
cd "$(dirname "$0")/.."
./starkad --help | grep -q -- "--no-device"
./starkad --version | grep -q "beta"
./starkad --doctor | grep -q "Starkad setup check"
if ./starkad --definitely-not-an-option >/dev/null 2>&1; then
  echo "unknown option was accepted" >&2
  exit 1
fi
if ./starkad --screenshot >/dev/null 2>&1; then
  echo "missing --screenshot value was accepted" >&2
  exit 1
fi
if SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software ./starkad --scale 999 >/dev/null 2>&1; then
  echo "out-of-range scale was accepted" >&2
  exit 1
fi
if SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software ./starkad --page -5 >/dev/null 2>&1; then
  echo "negative page was accepted" >&2
  exit 1
fi
echo "cli test: help, version, doctor and unknown-option handling passed"

# Diagnostic screenshots must not read, migrate or overwrite the live config.
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-cli-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/config/starkad" "$tmp/cache"
printf '{"marker":"do-not-touch"}\n' > "$tmp/config/starkad/config.json"
before="$(sha256sum "$tmp/config/starkad/config.json" | cut -d' ' -f1)"
XDG_CONFIG_HOME="$tmp/config" XDG_CACHE_HOME="$tmp/cache" \
  SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software \
  ./starkad --screenshot "$tmp/shot.png" --no-tray >/dev/null
after="$(sha256sum "$tmp/config/starkad/config.json" | cut -d' ' -f1)"
[ "$before" = "$after" ] || { echo "screenshot changed the live config" >&2; exit 1; }
[ -s "$tmp/shot.png" ]
echo "cli test: diagnostic screenshot leaves config unchanged"
