#!/bin/sh
# Plugin install safety and reinstall regression, using an isolated config and
# plugin directory. No deck, no network and no live user config are touched.
set -eu
cd "$(dirname "$0")/.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/starkad-install-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
export XDG_CONFIG_HOME="$tmp/config"
export XDG_CACHE_HOME="$tmp/cache"
mkdir -p "$tmp/plugins" "$tmp/source" "$tmp/source/evil"

cat > "$tmp/source/manifest.json" <<'EOF'
{"id":"com.starkad.install-test","name":"Install Test","version":"1.0.0","author":"test","command":["python3","plugin.py"],"actions":[{"id":"test","name":"Test","icon":"bolt","description":"test action"}]}
EOF
cat > "$tmp/source/plugin.py" <<'EOF'
import sys
print("ready", flush=True)
for line in sys.stdin:
    pass
EOF
cat > "$tmp/source/evil/manifest.json" <<'EOF'
{"id":"../victim","name":"Evil","version":"1.0.0","author":"test","command":["true"],"actions":[]}
EOF
printf 'keep me\n' > "$tmp/victim"

./starkad --reset-config >/dev/null
python3 - "$XDG_CONFIG_HOME/starkad/config.json" "$tmp/plugins" <<'PY'
import json, sys
p, plugin_dir = sys.argv[1:3]
with open(p, encoding="utf-8") as f:
    cfg = json.load(f)
cfg.setdefault("settings", {})["plugin_dir"] = plugin_dir
with open(p, "w", encoding="utf-8") as f:
    json.dump(cfg, f)
PY

./starkad --install-plugin "$tmp/source" >/dev/null
[ -f "$tmp/plugins/com.starkad.install-test.sdPlugin/manifest.json" ]

# The default policy must reject replacing an installed plugin from a different source.
if ./starkad --install-plugin "$tmp/source" >/dev/null 2>&1; then
  echo "plugin install silently replaced an existing plugin" >&2
  exit 1
fi

# Reinstall from the installed destination must not delete it before copying.
./starkad --install-plugin "$tmp/plugins/com.starkad.install-test.sdPlugin" >/dev/null
[ -f "$tmp/plugins/com.starkad.install-test.sdPlugin/plugin.py" ]

# A symlinked source must be copied, never turned into a link or followed for
# deletion.
ln -s "$tmp/source" "$tmp/source-link"
rm -rf "$tmp/plugins/com.starkad.install-test.sdPlugin"
./starkad --install-plugin "$tmp/source-link" >/dev/null
rm -rf "$tmp/plugins/com.starkad.install-test.sdPlugin"
./starkad --install-plugin "$tmp/source-link" >/dev/null
[ -f "$tmp/source/manifest.json" ]
[ -f "$tmp/plugins/com.starkad.install-test.sdPlugin/manifest.json" ]
[ ! -L "$tmp/plugins/com.starkad.install-test.sdPlugin" ]

# A pre-existing symlinked destination must not be traversed on replacement.
mkdir -p "$tmp/victim-link-target"
printf 'keep
' > "$tmp/victim-link-target/keep"
rm -rf "$tmp/plugins/com.starkad.install-test.sdPlugin"
ln -s "$tmp/victim-link-target" "$tmp/plugins/com.starkad.install-test.sdPlugin"
STARKAD_ALLOW_PLUGIN_REPLACE=1 ./starkad --install-plugin "$tmp/source" >/dev/null
[ "$(cat "$tmp/victim-link-target/keep")" = "keep" ]

# A traversal-shaped manifest id must not touch a sibling victim.
./starkad --install-plugin "$tmp/source/evil" >/dev/null 2>&1 || true
[ "$(cat "$tmp/victim")" = "keep me" ]

# Interrupted transaction artifacts are recovered on the next install.
mkdir -p "$tmp/plugins/.starkad-stage-stale"
mv "$tmp/plugins/com.starkad.install-test.sdPlugin" "$tmp/plugins/.com.starkad.install-test.sdPlugin.old-1"
STARKAD_ALLOW_PLUGIN_REPLACE=1 ./starkad --install-plugin "$tmp/source" >/dev/null
[ -f "$tmp/plugins/com.starkad.install-test.sdPlugin/manifest.json" ]
[ ! -d "$tmp/plugins/.starkad-stage-stale" ]

# No staging or backup directories should survive.
if find "$tmp/plugins" -maxdepth 1 \( -name '.starkad-*' -o -name '.*.old-*' \) | grep -q .; then
  echo "plugin install left staging files" >&2
  exit 1
fi
echo "plugin install test: safe install, reinstall and traversal rejection passed"

# Elgato entry points must stay inside the plugin tree and resolve to a regular
# file. Missing, absolute, traversal, directory and escaping-symlink paths are
# all rejected before installation.
mkdir -p "$tmp/outside" "$tmp/entry" "$tmp/entry/actions" "$tmp/entry/file-dir"
printf 'outside\n' > "$tmp/outside/plugin.js"
ln -s "$tmp/outside/plugin.js" "$tmp/entry/link.js"
make_entry_plugin() {
  cat > "$tmp/entry/manifest.json" <<JSON
{"UUID":"com.starkad.entry-test","Name":"Entry Test","Version":"1.0.0","Author":"test","CodePathLin":"$1","Actions":[{"UUID":"com.starkad.entry-test.action","Name":"Test"}]}
JSON
}
for entry in "../outside/plugin.js" "missing.js" "/tmp/outside/plugin.js" "file-dir" "link.js"; do
  make_entry_plugin "$entry"
  if ./starkad --install-plugin "$tmp/entry" >/dev/null 2>&1; then
    echo "plugin install accepted unsafe entry point: $entry" >&2
    exit 1
  fi
done
[ ! -e "$tmp/plugins/com.starkad.entry-test.sdPlugin" ]
