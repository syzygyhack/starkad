#!/bin/sh
# CLI contract checks: no window or deck is opened.
set -eu
cd "$(dirname "$0")/.."

./starkad --help | grep -q -- "--no-device"
./starkad --version | grep -q "0.1.0"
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
echo "cli test: help, version and unknown-option handling passed"

# A held instance lock must make a second editor refuse to start, independent
# of the optional XDG environment.
locktmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-lock-test.XXXXXX")"
mkdir -p "$locktmp/config" "$locktmp/cache"
lockdir="/run/user/$(id -u)/starkad"
mkdir -p "$lockdir"
lockfile="$lockdir/instance.lock"
: > "$lockfile"
python3 - "$lockfile" "$locktmp/ready" <<'PY' &
import fcntl, pathlib, sys, time
with open(sys.argv[1], "a+") as f:
    fcntl.lockf(f, fcntl.LOCK_EX)
    pathlib.Path(sys.argv[2]).write_text("locked", encoding="utf-8")
    time.sleep(3)
PY
holder=$!
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  [ -s "$locktmp/ready" ] && break
  sleep 0.05
done
[ -s "$locktmp/ready" ] || { echo "lock helper did not start" >&2; exit 1; }
if XDG_RUNTIME_DIR="$locktmp/wrong-runtime" XDG_CONFIG_HOME="$locktmp/config" XDG_CACHE_HOME="$locktmp/cache" ./starkad --reset-config >"$locktmp/lock.txt" 2>&1; then
  kill "$holder" 2>/dev/null || true
  echo "second editor ignored a held instance lock" >&2
  exit 1
fi
wait "$holder" || true
rm -rf "$locktmp"
echo "cli test: second editor refuses a held instance lock"

# The doctor must not create, repair or back up a config while inspecting it.
tmpdoc="$(mktemp -d "${TMPDIR:-/tmp}/starkad-doctor-test.XXXXXX")"
tmpshot="$(mktemp -d "${TMPDIR:-/tmp}/starkad-cli-test.XXXXXX")"
trap 'rm -rf "$tmpdoc" "$tmpshot"' EXIT HUP INT TERM

mkdir -p "$tmpdoc/config" "$tmpdoc/cache"
XDG_CONFIG_HOME="$tmpdoc/config" XDG_CACHE_HOME="$tmpdoc/cache" ./starkad --doctor >"$tmpdoc/missing.txt"
grep -q "Starkad setup check" "$tmpdoc/missing.txt"
grep -q "Not created yet" "$tmpdoc/missing.txt"
[ ! -e "$tmpdoc/config/starkad/config.json" ] || { echo "doctor created a missing config" >&2; exit 1; }

mkdir -p "$tmpdoc/config/starkad"
printf '{"version":1,"broken"' > "$tmpdoc/config/starkad/config.json"
before="$(sha256sum "$tmpdoc/config/starkad/config.json" | cut -d' ' -f1)"
XDG_CONFIG_HOME="$tmpdoc/config" XDG_CACHE_HOME="$tmpdoc/cache" ./starkad --doctor >"$tmpdoc/invalid.txt"
after="$(sha256sum "$tmpdoc/config/starkad/config.json" | cut -d' ' -f1)"
[ "$before" = "$after" ] || { echo "doctor changed an invalid config" >&2; exit 1; }
[ -z "$(find "$tmpdoc/config" -name '*.invalid.*' -print 2>/dev/null)" ] || { echo "doctor created an invalid-config backup" >&2; exit 1; }
grep -q "FAIL.*Configuration" "$tmpdoc/invalid.txt"
echo "cli test: doctor is read-only for missing and invalid configs"

# Diagnostic screenshots must not read, migrate or overwrite the live config.
mkdir -p "$tmpshot/config/starkad" "$tmpshot/cache"
printf '{"marker":"do-not-touch"}\n' > "$tmpshot/config/starkad/config.json"
before="$(sha256sum "$tmpshot/config/starkad/config.json" | cut -d' ' -f1)"
XDG_CONFIG_HOME="$tmpshot/config" XDG_CACHE_HOME="$tmpshot/cache" \
  SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software \
  ./starkad --screenshot "$tmpshot/shot.png" --no-tray >/dev/null
after="$(sha256sum "$tmpshot/config/starkad/config.json" | cut -d' ' -f1)"
[ "$before" = "$after" ] || { echo "screenshot changed the live config" >&2; exit 1; }
[ -s "$tmpshot/shot.png" ]
echo "cli test: diagnostic screenshot leaves config unchanged"

# Backup/restore must be identity-safe and restore a validated copy.
mkdir -p "$tmpdoc/backup" "$tmpdoc/cfg2/starkad" "$tmpdoc/cache2"
printf '{"version":1,"brightness":75,"active_profile":"p","profiles":[{"id":"p","name":"P","pages":[{"id":"main","name":"Main","keys":[]}]}],"settings":{}}\n' > "$tmpdoc/cfg2/starkad/config.json"
cp "$tmpdoc/cfg2/starkad/config.json" "$tmpdoc/before.json"
if XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --backup-config "$tmpdoc/cfg2/starkad/config.json" >/dev/null 2>&1; then
  echo "backup onto the live config was accepted" >&2
  exit 1
fi
cmp "$tmpdoc/before.json" "$tmpdoc/cfg2/starkad/config.json"
XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --backup-config "$tmpdoc/backup/config.json" >/dev/null
cmp "$tmpdoc/backup/config.json" "$tmpdoc/cfg2/starkad/config.json"
XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null
cmp "$tmpdoc/backup/config.json" "$tmpdoc/cfg2/starkad/config.json"
printf '{"version":1,"brightness":1,"active_profile":"p","profiles":[{"id":"p","name":"P","pages":[{"id":"main","name":"Main","keys":[]}]}],"settings":{}}\n' > "$tmpdoc/cfg2/target.json"
ln -sf "$tmpdoc/cfg2/target.json" "$tmpdoc/cfg2/starkad/config.json"
XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null
if ! [ -L "$tmpdoc/cfg2/starkad/config.json" ] || ! cmp "$tmpdoc/backup/config.json" "$tmpdoc/cfg2/target.json"; then
  echo "restore replaced the symlink or wrote the wrong target" >&2
  exit 1
fi
echo "cli test: restore preserves a symlinked config"
printf '{"version":1,"brightness":1,"active_profile":"p","profiles":[{"id":"p","name":"P","pages":[{"id":"main","name":"Main","keys":[]}]}],"settings":{}}\n' > "$tmpdoc/cfg2/target2.json"
ln -sf "$tmpdoc/cfg2/target2.json" "$tmpdoc/cfg2/middle.json"
ln -sf "$tmpdoc/cfg2/middle.json" "$tmpdoc/cfg2/starkad/config.json"
XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null
if ! [ -L "$tmpdoc/cfg2/starkad/config.json" ] || ! [ -L "$tmpdoc/cfg2/middle.json" ] || ! cmp "$tmpdoc/backup/config.json" "$tmpdoc/cfg2/target2.json"; then
  echo "restore did not follow a two-level symlink chain" >&2
  exit 1
fi
echo "cli test: restore follows a two-level symlink chain"
rm -f "$tmpdoc/cfg2/middle.json" "$tmpdoc/cfg2/target2.json"
ln -sf "$tmpdoc/cfg2/missing.json" "$tmpdoc/cfg2/middle.json"
ln -sf "$tmpdoc/cfg2/middle.json" "$tmpdoc/cfg2/starkad/config.json"
if XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null 2>&1; then
  echo "restore accepted a dangling symlink target" >&2
  exit 1
fi
[ -L "$tmpdoc/cfg2/starkad/config.json" ] && echo "cli test: restore refuses a dangling symlink"
rm -f "$tmpdoc/cfg2/starkad/config.json"
XDG_CONFIG_HOME="$tmpdoc/cfg2" XDG_CACHE_HOME="$tmpdoc/cache2" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null
if ! cmp "$tmpdoc/backup/config.json" "$tmpdoc/cfg2/starkad/config.json"; then
  echo "restore did not recreate a missing config" >&2
  exit 1
fi
echo "cli test: restore recreates a missing config"
mkdir -p "$tmpdoc/fresh" "$tmpdoc/cache3"
XDG_CONFIG_HOME="$tmpdoc/fresh" XDG_CACHE_HOME="$tmpdoc/cache3" ./starkad --restore-config "$tmpdoc/backup/config.json" >/dev/null
if ! cmp "$tmpdoc/backup/config.json" "$tmpdoc/fresh/starkad/config.json"; then
  echo "restore did not create a fresh config directory" >&2
  exit 1
fi
echo "cli test: restore creates a fresh config directory"
