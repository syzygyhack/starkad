#!/bin/sh
# Native MPRIS regression test on a private D-Bus session.
# Starts dbus-daemon + tests/mpris_fake_player.py, then runs tests/mpris_test.odin.
set -e
cd "$(dirname "$0")/.."

if ! TMP="$(mktemp -d "${TMPDIR:-/tmp}/starkad-mpris.XXXXXX" 2>/dev/null)"; then
  mkdir -p "$PWD/.tmp"
  TMP="$(mktemp -d "$PWD/.tmp/starkad-mpris.XXXXXX")"
fi
cleanup() {
  if [ -n "${FAKE_PID:-}" ]; then kill "$FAKE_PID" 2>/dev/null || true; fi
  if [ -n "${DBUS_PID:-}" ]; then kill "$DBUS_PID" 2>/dev/null || true; fi
  rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

mkdir -p "$TMP/config" "$TMP/cache" "$TMP/run" "$TMP/tmp"
chmod 700 "$TMP/run"
export XDG_CONFIG_HOME="$TMP/config"
export XDG_CACHE_HOME="$TMP/cache"
export XDG_RUNTIME_DIR="$TMP/run"
export TMPDIR="$TMP/tmp"

DBUS_INFO="$TMP/dbus.info"
dbus-daemon --session --fork --address="unix:path=$TMP/bus" \
  --print-address=1 --print-pid=1 >"$DBUS_INFO"
DBUS_ADDRESS="$(sed -n '1p' "$DBUS_INFO")"
DBUS_PID="$(sed -n '2p' "$DBUS_INFO")"
export DBUS_SESSION_BUS_ADDRESS="$DBUS_ADDRESS"

FAKE_LOG="$TMP/fake-player.log"
export STARKAD_MPRIS_TEST_LOG="$FAKE_LOG"
python3 tests/mpris_fake_player.py >"$TMP/fake-player.out" 2>&1 &
FAKE_PID=$!

# Wait until the fake player has acquired its well-known name.
ready=0
i=0
while [ "$i" -lt 200 ]; do
  if grep -q '^ready$' "$FAKE_LOG" 2>/dev/null; then ready=1; break; fi
  if ! kill -0 "$FAKE_PID" 2>/dev/null; then break; fi
  sleep 0.05
  i=$((i + 1))
done
if [ "$ready" -ne 1 ]; then
  echo "error: fake MPRIS player did not become ready" >&2
  cat "$TMP/fake-player.out" >&2 || true
  exit 1
fi

mkdir -p .tmp
TMPDIR="$PWD/.tmp" odin run tests/mpris_test.odin -file \
  -collection:starkad=src -extra-linker-flags:"-L$PWD/lib" -out:tests/mpris_test
