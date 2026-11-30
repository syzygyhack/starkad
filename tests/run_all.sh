#!/bin/sh
# Build and run Starkad's regression probes.
set -e
cd "$(dirname "$0")/.."
ODIN_BIN="${ODIN_BIN:-odin}"
FLAGS="-collection:starkad=src -extra-linker-flags:-L$PWD/lib"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/starkad-test.XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT HUP INT TERM
export XDG_CONFIG_HOME="$TEST_ROOT/config"
export XDG_CACHE_HOME="$TEST_ROOT/cache"
export XDG_DATA_HOME="$TEST_ROOT/data"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME"
./build.sh
for t in config_test device_parse_test app_focus_test plugins_test multi_config_test screensaver_test video_test vars_test presets_test plugin_presets_test bundle_test trigger_test render_test marshal_test marshal_pretty_test marshal_norm_test; do
  echo "== $t"
  "$ODIN_BIN" run "tests/$t.odin" -file $FLAGS -out:"tests/$t"
done
if [ "${STARKAD_AUDIO_TEST:-0}" = "1" ]; then
  echo "== audio_test (opt-in: changes live audio, restores it)"
  "$ODIN_BIN" run tests/audio_test.odin -file $FLAGS -out:tests/audio_test
fi
echo "== bridge_test"
python3 tests/bridge_test.py
echo "== mpris_test"
sh tests/mpris_test.sh
echo "== cli_test"
sh tests/cli_test.sh
echo "== package_test"
sh tests/package_test.sh
echo "== plugin_install_test"
sh tests/plugin_install_test.sh
if command -v dpkg-deb >/dev/null 2>&1; then
  echo "== deb_test"
  sh tests/deb_test.sh
fi
echo "== config_guard_test"
sh tests/config_guard_test.sh
echo "== selftest"
./starkad --selftest
