#!/usr/bin/env python3
"""End-to-end check of the Elgato bridge against the bundled hello-world plugin.

Starts scripts/elgato_bridge.py exactly as the host does, sends will_appear with
a settings_json payload, and asserts the plugin renders from those settings and
responds to key_down. Skips (exit 0) when the sample plugin is not installed.
"""

import json
import os
import importlib.util
import select
import struct
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGIN = os.path.join(ROOT, "plugins", "com.elgato.hello-world.sdPlugin")
BRIDGE = os.path.join(ROOT, "scripts", "elgato_bridge.py")
CONTEXT = "bridge/test/0"
ACTION = "com.elgato.hello-world.newstring"


def fail(msg):
    print("bridge_test: FAIL:", msg)
    sys.exit(1)


def read_events(proc, deadline):
    events = []
    while time.time() < deadline:
        ready, _, _ = select.select([proc.stdout], [], [], 0.2)
        if not ready:
            continue
        line = proc.stdout.readline()
        if not line:
            break
        try:
            events.append(json.loads(line))
        except Exception:
            continue
    return events


def check_frame_limit():
    spec = importlib.util.spec_from_file_location("elgato_bridge", BRIDGE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    header = bytearray([0x81, 127]) + struct.pack("!Q", mod.MAX_FRAME + 1)
    try:
        mod.take_frames(header)
    except ValueError:
        return
    fail("oversized websocket frame was accepted")


def main():
    check_frame_limit()
    if not os.path.exists(os.path.join(PLUGIN, "manifest.json")):
        print("bridge_test: hello-world plugin not installed, skipping")
        return 0
    env = os.environ.copy()
    env["XDG_CONFIG_HOME"] = tempfile.mkdtemp(prefix="starkad-bridge-config-")
    env["XDG_CACHE_HOME"] = tempfile.mkdtemp(prefix="starkad-bridge-cache-")
    proc = subprocess.Popen(
        [sys.executable, BRIDGE, PLUGIN],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        text=True, bufsize=1, env=env,
    )
    try:
        time.sleep(0.8)
        proc.stdin.write(json.dumps({
            "type": "will_appear", "context": CONTEXT, "action": ACTION,
            "settings_json": json.dumps({"titleKey": "on"}),
        }) + "\n")
        proc.stdin.flush()
        events = read_events(proc, time.time() + 6.0)
        titles = [e.get("title", "") for e in events if e.get("type") == "set_title"]
        if not any("On" in t for t in titles):
            fail(f"expected a title from settings_json, got {titles!r}")
        print("bridge_test: initial title:", titles[-1])

        proc.stdin.write(json.dumps({
            "type": "key_down", "context": CONTEXT, "action": ACTION,
            "settings_json": json.dumps({"titleKey": "on"}),
        }) + "\n")
        proc.stdin.flush()
        events = read_events(proc, time.time() + 5.0)
        titles = [e.get("title", "") for e in events if e.get("type") == "set_title"]
        if not titles:
            fail("plugin did not update its title after key_down")
        print("bridge_test: after key_down:", titles[-1])
    finally:
        try:
            proc.stdin.close()
        except Exception:
            pass
        try:
            proc.wait(timeout=3)
        except Exception:
            proc.terminate()
    print("bridge_test: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
