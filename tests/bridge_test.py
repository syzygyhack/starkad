#!/usr/bin/env python3
"""End-to-end check of the Elgato bridge against the bundled hello-world plugin.

Starts scripts/elgato_bridge.py exactly as the host does, sends will_appear with
a settings_json payload, and asserts the plugin renders from those settings and
responds to key_down. Skips (exit 0) when the sample plugin is not installed.
"""

import base64
import json
import os
import importlib.util
import queue
import shutil
import select
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLUGIN = os.path.join(ROOT, "plugins", "com.elgato.hello-world.sdPlugin")
BRIDGE = os.path.join(ROOT, "scripts", "elgato_bridge.py")
CONTEXT = "bridge/test/0"
ACTION = "com.elgato.hello-world.newstring"


def fail(msg):
    print("bridge_test: FAIL:", msg)
    sys.exit(1)


def read_events(proc, deadline):
    if not hasattr(proc, "_event_queue"):
        proc._event_queue = queue.Queue()
        def pump():
            for line in proc.stdout:
                proc._event_queue.put(line)
            proc._event_queue.put(None)
        threading.Thread(target=pump, daemon=True).start()
    events = []
    while time.time() < deadline:
        try:
            line = proc._event_queue.get(timeout=min(0.2, max(0.0, deadline - time.time())))
        except queue.Empty:
            continue
        if line is None:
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


def check_manifest_compat():
    spec = importlib.util.spec_from_file_location("elgato_bridge", BRIDGE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    root = tempfile.mkdtemp(prefix="starkad-bridge-manifest-")
    try:
        with open(os.path.join(root, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump({"UUID": "com.example.test", "CodePath": "bin/legacy.js",
                       "Actions": [{"Name": "Legacy"}]}, f)
        with open(os.path.join(root, "manifest.linux.json"), "w", encoding="utf-8") as f:
            json.dump({"CodePathLin": "bin/linux.js",
                       "Actions": [{"Name": "Linux"}]}, f)
        old_cols = os.environ.get("STARKAD_DEVICE_COLS")
        old_rows = os.environ.get("STARKAD_DEVICE_ROWS")
        old_type = os.environ.get("STARKAD_DEVICE_TYPE")
        os.environ["STARKAD_DEVICE_COLS"] = "8"
        os.environ["STARKAD_DEVICE_ROWS"] = "4"
        os.environ["STARKAD_DEVICE_TYPE"] = "2"
        try:
            bridge = mod.Bridge(root)
        finally:
            if old_cols is None: os.environ.pop("STARKAD_DEVICE_COLS", None)
            else: os.environ["STARKAD_DEVICE_COLS"] = old_cols
            if old_rows is None: os.environ.pop("STARKAD_DEVICE_ROWS", None)
            else: os.environ["STARKAD_DEVICE_ROWS"] = old_rows
            if old_type is None: os.environ.pop("STARKAD_DEVICE_TYPE", None)
            else: os.environ["STARKAD_DEVICE_TYPE"] = old_type
        if not bridge._code_path().endswith("bin/linux.js"):
            fail("CodePathLin did not win over CodePath")
        if bridge.manifest.get("Actions", [{}])[0].get("Name") != "Linux":
            fail("manifest.linux.json was not merged")
        if mod.deep_merge({"keep": 1, "drop": 2}, {"drop": None}) != {"keep": 1}:
            fail("null overlay did not delete the base member")
        if (bridge.device_cols, bridge.device_rows, bridge.device_type) != (8, 4, 2):
            fail(f"device geometry/type ignored: {bridge.device_cols}x{bridge.device_rows} type {bridge.device_type}")
    finally:
        import shutil
        shutil.rmtree(root, ignore_errors=True)


def check_manifest_escape():
    spec = importlib.util.spec_from_file_location("elgato_bridge", BRIDGE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    root = tempfile.mkdtemp(prefix="starkad-bridge-escape-")
    old_config, old_cache = mod.CONFIG_DIR, mod.CACHE_DIR
    mod.CONFIG_DIR = os.path.join(root, "config")
    mod.CACHE_DIR = os.path.join(root, "cache")
    mod.LOG_PATH = os.path.join(mod.CACHE_DIR, "elgato_bridge.log")
    os.makedirs(mod.CONFIG_DIR, exist_ok=True)
    os.makedirs(mod.CACHE_DIR, exist_ok=True)
    try:
        with open(os.path.join(root, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump({"UUID": "../../escape", "CodePath": "../outside.js"}, f)
        bridge = mod.Bridge(root)
        if bridge.plugin_uuid != "com.starkad.plugin":
            fail("unsafe plugin UUID was accepted")
        if bridge._code_path():
            fail("plugin CodePath escaped the plugin directory")
    finally:
        mod.CONFIG_DIR, mod.CACHE_DIR = old_config, old_cache
        shutil.rmtree(root, ignore_errors=True)


def check_inspector():
    spec = importlib.util.spec_from_file_location("elgato_bridge", BRIDGE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    root = tempfile.mkdtemp(prefix="starkad-inspector-")
    old_cache = mod.CACHE_DIR
    old_config = mod.CONFIG_DIR
    tmp_cache = tempfile.mkdtemp(prefix="starkad-inspector-cache-")
    tmp_config = tempfile.mkdtemp(prefix="starkad-inspector-config-")
    mod.CACHE_DIR = tmp_cache
    mod.CONFIG_DIR = tmp_config
    try:
        ui = os.path.join(root, "ui")
        os.makedirs(ui)
        with open(os.path.join(root, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump({"UUID": "com.example.inspector", "Name": "Inspector",
                       "PropertyInspectorPath": "ui/inspector.html",
                       "Actions": [{"UUID": "act", "Name": "Act",
                                   "PropertyInspectorPath": "ui/inspector.html"}]}, f)
        with open(os.path.join(ui, "inspector.html"), "w", encoding="utf-8") as f:
            f.write("<html><body><script>function connectElgatoStreamDeckSocket() {}</script></body></html>")
        with open(os.path.join(ui, "style.css"), "w", encoding="utf-8") as f:
            f.write("body { color: red; }")
        bridge = mod.Bridge(root)
        bridge.start_inspector()
        # Inspector registration requires a live action context; establish one
        # just as the host would before opening the property inspector.
        bridge.host_message({"type": "will_appear", "context": "default/main/1", "action": "act",
                             "settings_json": "{}"})
        if not bridge.inspector_url:
            fail("inspector URL was not created")
        body = urllib.request.urlopen(bridge.inspector_url + "&context=default/main/1&action=act", timeout=5).read().decode()
        if "connectElgatoStreamDeckSocket" not in body or "const info =" not in body:
            fail("inspector HTML was not injected")
        with bridge.pi_lock:
            inspector_id = next(iter(bridge.inspector_sessions))
        asset = bridge.inspector_url.split("/inspector?", 1)[0] + f"/inspector/{bridge.inspector_token}/ui/style.css"
        if "color: red" not in urllib.request.urlopen(asset, timeout=5).read().decode():
            fail("inspector asset was not served")
        # Exercise the browser property-inspector WebSocket and settings flow.
        parsed = bridge.inspector_url.split("/")
        host, port = parsed[2].split(":")
        sock = socket.create_connection((host, int(port)), 3)
        try:
            key = base64.b64encode(os.urandom(16)).decode()
            request = (f"GET /ws HTTP/1.1\r\n"
                       f"Host: {host}:{port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                       f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n")
            sock.sendall(request.encode())
            if b"101 Switching Protocols" not in sock.recv(4096):
                fail("property inspector websocket was refused")
            def send_frame(opcode, data, fin):
                mask = os.urandom(4)
                masked = bytes(c ^ mask[i % 4] for i, c in enumerate(data))
                first = (0x80 if fin else 0) | opcode
                if len(data) < 126:
                    header = bytes([first, 0x80 | len(data)])
                else:
                    header = bytes([first, 0x80 | 126]) + struct.pack("!H", len(data))
                sock.sendall(header + mask + masked)

            def send_json(message):
                send_frame(0x1, json.dumps(message).encode(), True)
            # A connection that has not registered must not be able to mutate
            # settings, even if it guesses a context.
            send_json({"event": "setSettings", "context": "default/main/1", "action": "act",
                       "payload": {"settings": {"enabled": False}}})
            time.sleep(0.1)
            if bridge.settings.get("default/main/1"):
                fail("unregistered property inspector changed settings")
            send_json({"event": "registerPropertyInspector", "uuid": inspector_id})
            # A valid inspector message may arrive as fragmented WebSocket
            # frames; it must be reassembled just like the plugin path.
            fragmented = json.dumps({"event": "setSettings", "context": "default/main/1", "action": "act",
                                     "payload": {"settings": {"enabled": True}}}).encode()
            split = max(1, len(fragmented) // 2)
            send_frame(0x1, fragmented[:split], False)
            send_frame(0x0, fragmented[split:], True)

            def wait_for_settings_after_register():
                buf = bytearray()
                deadline = time.time() + 3.0
                while time.time() < deadline:
                    try:
                        frames = mod.take_frames(buf)
                    except ValueError:
                        fail("property inspector sent invalid websocket frames")
                    for opcode, payload, _fin in frames:
                        if opcode != 0x1:
                            continue
                        try:
                            event = json.loads(payload.decode())
                        except Exception:
                            continue
                        if event.get("event") == "didReceiveSettings" and event.get("payload", {}).get("settings", {}).get("enabled") is True:
                            return True
                    ready, _, _ = select.select([sock], [], [], 0.1)
                    if not ready:
                        continue
                    data = sock.recv(65536)
                    if not data:
                        break
                    buf.extend(data)
                return False

            if not wait_for_settings_after_register():
                fail("property inspector setSettings did not return settings")
            # A context that disappears invalidates the live inspector. The old
            # socket must not be able to write settings under a reused context.
            bridge.host_message({"type": "will_disappear", "context": "default/main/1", "action": "act"})
            time.sleep(0.2)
            with bridge.pi_lock:
                stale = [c for c in bridge.pi_clients if c.context == "default/main/1"]
            if stale:
                fail("disappeared action left a live property inspector")
        finally:
            sock.close()
        bridge.stop_inspector()
    finally:
        mod.CACHE_DIR = old_cache
        mod.CONFIG_DIR = old_config
        import shutil
        shutil.rmtree(root, ignore_errors=True)
        shutil.rmtree(tmp_cache, ignore_errors=True)
        shutil.rmtree(tmp_config, ignore_errors=True)


def main():
    check_frame_limit()
    check_manifest_compat()
    check_manifest_escape()
    check_inspector()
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
        events = read_events(proc, time.time() + 10.0)
        titles = [e.get("title", "") for e in events if e.get("type") == "set_title"]
        if not any("On" in t for t in titles):
            fail(f"expected a title from settings_json, got {titles!r}")
        print("bridge_test: initial title:", titles[-1])

        proc.stdin.write(json.dumps({
            "type": "key_down", "context": CONTEXT, "action": ACTION,
            "settings_json": json.dumps({"titleKey": "on"}),
        }) + "\n")
        proc.stdin.flush()
        events = read_events(proc, time.time() + 10.0)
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
