#!/usr/bin/env bash
# Build Starkad. Requires Odin, a C compiler, and SDL2/X11/Xtst runtime libraries.
set -euo pipefail
cd "$(dirname "$0")"

ODIN_BIN="${ODIN_BIN:-odin}"
if ! command -v "$ODIN_BIN" >/dev/null 2>&1; then
  echo "error: odin not found. Install Odin or set ODIN_BIN." >&2
  exit 1
fi

ODIN_ROOT="$("$ODIN_BIN" root)"
STB_LIB="$ODIN_ROOT/vendor/stb/lib"
if [ ! -f "$STB_LIB/stb_image.a" ] || [ ! -f "$STB_LIB/stb_image_write.a" ] || [ ! -f "$STB_LIB/stb_truetype.a" ]; then
  echo "building vendored stb libraries..."
  (cd "$ODIN_ROOT/vendor/stb/src" && sh build_stb.sh unix)
fi

mkdir -p lib
LDCONFIG="${LDCONFIG:-$(command -v ldconfig 2>/dev/null || true)}"
if [ -z "$LDCONFIG" ] && [ -x /sbin/ldconfig ]; then
  LDCONFIG=/sbin/ldconfig
fi
if [ -z "$LDCONFIG" ]; then
  echo "error: ldconfig not found (install libc-bin)." >&2
  exit 1
fi
arch_tag=""
case "$(uname -m)" in
  x86_64) arch_tag="x86-64" ;;
  i?86) arch_tag="i386" ;;
  aarch64) arch_tag="AArch64" ;;
  arm*) arch_tag="ARM" ;;
esac
link_runtime() {
  local soname="$1" linkname="$2"
  local path
  path="$("$LDCONFIG" -p 2>/dev/null | awk -v n="$soname" -v a="$arch_tag" '$1 == n && (a == "" || index($0, a)) { print $NF; exit }')"
  if [ -z "$path" ]; then
    echo "error: $soname not found for $(uname -m). Install the runtime package (e.g. libsdl2-2.0-0, libx11-6, libxtst6)." >&2
    exit 1
  fi
  ln -sf "$path" "lib/$linkname"
}

link_runtime "libSDL2-2.0.so.0" "libSDL2.so"
link_runtime "libX11.so.6" "libX11.so"
link_runtime "libXtst.so.6" "libXtst.so"
link_runtime "libXss.so.1" "libXss.so"

echo "building starkad..."
# Keep panic locations useful without embedding the builder's absolute source
# paths, so identical source and toolchain produce identical binaries.
"$ODIN_BIN" build src -collection:starkad=src -out:starkad \
  -source-code-locations:filename \
  -extra-linker-flags:"-L$PWD/lib"

echo "built: $PWD/starkad"
echo "run:   ./starkad"
