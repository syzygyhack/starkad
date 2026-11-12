#!/usr/bin/env python3
"""Elgato Stream Deck plugin adapter for Starkad.

Starkad speaks newline-delimited JSON on stdio. Elgato SDK plugins are separate
processes that connect to a WebSocket server on localhost and exchange JSON
events. This bridge starts the plugin with the usual -port/-pluginUUID/
-registerEvent/-info arguments, hosts a minimal WebSocket server (stdlib only),
and translates between the two protocols.

The event loop is deliberately single-threaded: a select() over stdin and the
plugin socket. Earlier versions used worker threads and hit a class of hangs
where a thread waiting on an already-set Event never resumed; one loop avoids
that entirely.

Usage (from a generated manifest):
    python3 elgato_bridge.py /path/to/com.example.plugin.sdPlugin
"""

import base64
import ctypes
import glob
import hashlib
import json
import os
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MAX_HANDSHAKE = 16 * 1024
MAX_FRAME = 1024 * 1024
MAX_RX_BUFFER = 2 * MAX_FRAME
MAX_STDIN_LINE = 256 * 1024
MAX_OUTBOX = 256
SEND_TIMEOUT = 2.0

def node_version_key(path):
    match = re.search(r"v?(\d+)\.(\d+)\.(\d+)", path)
    return tuple(int(part) for part in match.groups()) if match else (0, 0, 0)


def find_node():
    """Find Node even when a desktop launch does not inherit the shell PATH."""
    candidates = []
    explicit = os.environ.get("STARKAD_NODE", "").strip()
    if explicit:
        candidates.append(explicit)
    candidates.append(shutil.which("node"))
    home = os.path.expanduser("~")
    candidates += [
        os.path.join(home, ".volta", "bin", "node"),
        os.path.join(home, ".local", "bin", "node"),
        os.path.join(home, ".nvm", "current", "bin", "node"),
        "/usr/local/bin/node",
        "/usr/bin/node",
    ]
    candidates += sorted(glob.glob(os.path.join(home, ".nvm", "versions", "node", "*", "bin", "node")), key=node_version_key, reverse=True)
    candidates += sorted(glob.glob(os.path.join(home, ".local", "share", "fnm", "node-versions", "*", "installation", "bin", "node")), key=node_version_key, reverse=True)
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None

CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "starkad")
CONFIG_DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")), "starkad")
IMAGE_CACHE = os.path.join(CACHE_DIR, "elgato_images")
LOG_PATH = os.path.join(CACHE_DIR, "elgato_bridge.log")
DEBUG = bool(os.environ.get("STARKAD_BRIDGE_DEBUG"))


def log(*args):
    line = "[elgato-bridge] " + " ".join(str(a) for a in args)
    if DEBUG:
        print(line, file=sys.stderr, flush=True)
    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        try:
            if os.path.getsize(LOG_PATH) > 1024 * 1024:
                os.replace(LOG_PATH, LOG_PATH + ".1")
        except OSError:
            pass
        fd = os.open(LOG_PATH, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        try:
            os.chmod(LOG_PATH, 0o600)
        except OSError:
            pass
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass


def ws_handshake(conn):
    request = b""
    while b"\r\n\r\n" not in request:
        chunk = conn.recv(4096)
        if not chunk:
            raise ConnectionError("closed during handshake")
        request += chunk
        if len(request) > MAX_HANDSHAKE:
            raise ConnectionError("handshake too large")
    key = None
    for line in request.decode("latin-1").split("\r\n"):
        if line.lower().startswith("sec-websocket-key:"):
            key = line.split(":", 1)[1].strip()
    if not key:
        raise ConnectionError("no websocket key")
    accept = base64.b64encode(hashlib.sha1((key + GUID).encode("ascii")).digest()).decode("ascii")
    response = (
        "HTTP/1.1 101 Switching Protocols\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Accept: {accept}\r\n\r\n"
    )
    conn.sendall(response.encode("ascii"))


def ws_frame(payload, opcode=0x1):
    data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
    return ws_control(opcode, data)


def ws_control(opcode, data=b""):
    header = bytearray([0x80 | opcode])
    n = len(data)
    if n < 126:
        header.append(n)
    elif n < 65536:
        header.append(126)
        header += struct.pack("!H", n)
    else:
        header.append(127)
        header += struct.pack("!Q", n)
    return bytes(header) + data


def take_frames(buf):
    """Parse complete client frames from buf (bytearray), consuming them.

    Returns a list of (opcode, payload). Incomplete tails stay in buf.
    """
    out = []
    while len(buf) >= 2:
        fin = bool(buf[0] & 0x80)
        opcode = buf[0] & 0x0F
        masked = bool(buf[1] & 0x80)
        length = buf[1] & 0x7F
        offset = 2
        if length == 126:
            if len(buf) < 4:
                break
            length = struct.unpack("!H", bytes(buf[2:4]))[0]
            offset = 4
        elif length == 127:
            if len(buf) < 10:
                break
            length = struct.unpack("!Q", bytes(buf[2:10]))[0]
            offset = 10
        if length > MAX_FRAME:
            raise ValueError("websocket frame too large")
        mask = None
        if masked:
            if len(buf) < offset + 4:
                break
            mask = bytes(buf[offset:offset + 4])
            offset += 4
        if len(buf) < offset + length:
            break
        payload = bytes(buf[offset:offset + length])
        del buf[:offset + length]
        if mask:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        out.append((opcode, payload, fin))
    return out


def _pdeathsig():
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(1, 15, 0, 0, 0)  # PR_SET_PDEATHSIG, SIGTERM
    except Exception:
        pass


def settings_object(settings):
    if isinstance(settings, dict):
        return dict(settings)
    out = {}
    for item in settings or []:
        if isinstance(item, dict) and "key" in item:
            out[item["key"]] = item.get("value")
    return out


def atomic_json(path, value):
    """Write JSON with a private same-directory temp file and atomic replace."""
    tmp = None
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".starkad-settings-", dir=os.path.dirname(path))
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(value, f)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
        tmp = None
    except Exception as exc:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
        log("settings write failed:", exc)


def deep_merge(base, overlay):
    """Recursive dict merge; overlay wins, lists are replaced."""
    if not isinstance(base, dict) or not isinstance(overlay, dict):
        return overlay
    result = dict(base)
    for key, value in overlay.items():
        if value is None:
            result.pop(key, None)
        elif isinstance(result.get(key), dict) and isinstance(value, dict):
            result[key] = deep_merge(result[key], value)
        else:
            result[key] = value
    return result


class Bridge:
    def __init__(self, plugin_dir):
        self.plugin_dir = os.path.abspath(plugin_dir)
        self.manifest = self._load_manifest()
        self.plugin_uuid = self.manifest.get("UUID") or "com.starkad.plugin"
        self.register_event = "registerPlugin"
        self.port = None
        self.conn = None
        self.proc = None
        self.registered = False
        self.rx = bytearray()
        self.outbox = []
        self.contexts = {}
        self.states = {}
        self.frag_opcode = None
        self.frag_payload = b""
        try:
            self.device_cols = max(1, int(os.environ.get("STARKAD_DEVICE_COLS", "5")))
            self.device_rows = max(1, int(os.environ.get("STARKAD_DEVICE_ROWS", "3")))
            self.device_type = max(0, int(os.environ.get("STARKAD_DEVICE_TYPE", "0")))
        except ValueError:
            self.device_cols, self.device_rows, self.device_type = 5, 3, 0
        self.settings = self._load_settings()
        self.globals = self._load_globals()
        self.closed = False
        self.stdin_buf = b""

    # -- manifest ---------------------------------------------------------
    def _load_manifest(self):
        with open(os.path.join(self.plugin_dir, "manifest.json"), "r", encoding="utf-8") as f:
            manifest = json.load(f)
        # Elgato/OpenDeck plugins may ship a platform overlay; prefer the Linux
        # values without changing the shared manifest.
        linux_path = os.path.join(self.plugin_dir, "manifest.linux.json")
        try:
            with open(linux_path, "r", encoding="utf-8") as f:
                overlay = json.load(f)
            if isinstance(overlay, dict):
                manifest = deep_merge(manifest, overlay)
        except Exception:
            pass
        return manifest

    def _code_path(self):
        code = self.manifest.get("CodePathLin") or self.manifest.get("CodePath") or ""
        return os.path.join(self.plugin_dir, code)

    def _globals_path(self):
        return os.path.join(CONFIG_DIR, f"elgato_global_{self.plugin_uuid}.json")

    def _settings_path(self):
        return os.path.join(CONFIG_DIR, f"elgato_settings_{self.plugin_uuid}.json")

    def _load_settings(self):
        try:
            with open(self._settings_path(), "r", encoding="utf-8") as f:
                data = json.load(f)
                return data if isinstance(data, dict) else {}
        except Exception:
            return {}

    def _save_settings(self):
        atomic_json(self._settings_path(), self.settings)

    def _load_globals(self):
        try:
            with open(self._globals_path(), "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return {}

    def _save_globals(self):
        atomic_json(self._globals_path(), self.globals)

    # -- process ----------------------------------------------------------
    def start_plugin(self):
        code = self._code_path()
        if not os.path.exists(code):
            log("CodePath missing:", code)
            return False
        if code.endswith(".js"):
            node = find_node()
            if not node:
                log("node not found; install Node.js or set STARKAD_NODE")
                return False
            cmd = [node, code]
        elif code.endswith(".py"):
            cmd = [sys.executable, code]
        else:
            cmd = [code]
        info = {
            "application": {"language": "en", "platform": "linux", "version": "6.5.0"},
            "plugin": {"version": self.manifest.get("Version", "0.0.0.0"), "uuid": self.plugin_uuid},
            "devicePixelRatio": 1,
            "colors": {},
            "devices": [{"id": "starkad", "name": "Starkad",
                         "size": {"columns": self.device_cols, "rows": self.device_rows},
                         "type": self.device_type}],
        }
        cmd += ["-port", str(self.port), "-pluginUUID", self.plugin_uuid,
                "-registerEvent", self.register_event, "-info", json.dumps(info)]
        log("starting plugin:", " ".join(cmd))
        self.proc = subprocess.Popen(
            cmd, cwd=self.plugin_dir,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL if not DEBUG else sys.stderr,
            stderr=subprocess.DEVNULL if not DEBUG else sys.stderr,
            preexec_fn=_pdeathsig,
        )
        log("plugin pid", self.proc.pid)
        return True

    def stop_plugin(self):
        if not self.proc:
            return
        try:
            self.proc.terminate()
            self.proc.wait(timeout=2)
        except Exception:
            try:
                self.proc.kill()
                self.proc.wait(timeout=2)
            except Exception:
                pass

    # -- protocol translation --------------------------------------------
    def _send_raw(self, data):
        if not self.conn or self.closed:
            return False
        old_timeout = self.conn.gettimeout()
        try:
            self.conn.settimeout(SEND_TIMEOUT)
            self.conn.sendall(data)
            return True
        except Exception as e:
            log("send failed:", e)
            self.closed = True
            return False
        finally:
            try:
                self.conn.settimeout(old_timeout)
            except OSError:
                pass

    def to_plugin(self, msg):
        if self.registered and self.conn and not self.closed:
            self._send_raw(ws_frame(msg))
        else:
            if len(self.outbox) >= MAX_OUTBOX:
                log("outbox full; closing bridge")
                self.closed = True
                return
            self.outbox.append(msg)

    def flush_outbox(self):
        if not self.registered or not self.conn or self.closed:
            return
        queued = self.outbox
        self.outbox = []
        for msg in queued:
            if not self._send_raw(ws_frame(msg)):
                break

    def reply_settings(self, ctx):
        settings = self.settings.get(ctx, {})
        action = self.contexts.get(ctx, "")
        self.to_plugin({
            "event": "didReceiveSettings",
            "action": action,
            "context": ctx,
            "device": "starkad",
            "payload": {"settings": settings, "coordinates": self._coords(ctx),
                        "state": self.states.get(ctx, 0), "isInMultiAction": False, "controller": "Keypad"},
        })

    def _rasterize_svg(self, path):
        try:
            import cairosvg  # optional
            out = path[:-4] + ".png"
            cairosvg.svg2png(url=path, write_to=out)
            return out
        except Exception:
            log("SVG image not rasterized (install cairosvg):", path)
            return None

    def _state_image(self, ctx, state):
        action = self.contexts.get(ctx, "")
        for a in self.manifest.get("Actions") or []:
            if a.get("UUID") != action:
                continue
            states = a.get("States") or []
            if state < 0 or state >= len(states):
                return None
            img = (states[state] or {}).get("Image")
            if not img:
                return None
            base = img if os.path.isabs(img) else os.path.join(self.plugin_dir, img)
            for suffix in ("", ".png", ".jpg", ".jpeg", ".svg"):
                cand = base + suffix
                if os.path.exists(cand):
                    if cand.endswith(".svg"):
                        return self._rasterize_svg(cand)
                    return cand
            return None
        return None

    def from_plugin(self, msg):
        if not isinstance(msg, dict):
            log("ignoring non-object plugin message")
            return
        event = msg.get("event")
        ctx = msg.get("context") or ""
        payload = msg.get("payload")
        if payload is None:
            payload = {}
        if isinstance(payload, str):
            try:
                payload = json.loads(payload)
            except Exception:
                payload = {}
        if not isinstance(payload, dict):
            log("ignoring non-object plugin payload")
            return
        if event == self.register_event or event == "registerPlugin":
            self.registered = True
            log("plugin registered")
            self.flush_outbox()
            return
        if event == "setTitle":
            title = " ".join(str(payload.get("title", "")).split())
            print(json.dumps({"type": "set_title", "context": ctx, "title": title}), flush=True)
            return
        if event == "setState":
            try:
                state = int(payload.get("state", 0) or 0)
            except Exception:
                state = 0
            self.states[ctx] = state
            path = self._state_image(ctx, state)
            if path:
                print(json.dumps({"type": "set_image", "context": ctx, "image": path}), flush=True)
            return
        if event == "setImage":
            image = payload.get("image", "")
            if isinstance(image, str) and image.startswith("data:"):
                try:
                    head, b64 = image.split(",", 1)
                    if "svg" in head:
                        ext = ".svg"
                    elif "jpeg" in head or "jpg" in head:
                        ext = ".jpg"
                    else:
                        ext = ".png"
                    os.makedirs(IMAGE_CACHE, exist_ok=True)
                    digest = hashlib.sha1(f"{self.plugin_uuid}|{ctx}|{payload.get('state', 0)}".encode()).hexdigest()[:16]
                    path = os.path.join(IMAGE_CACHE, f"{digest}{ext}")
                    tmp = path + ".tmp"
                    with open(tmp, "wb") as f:
                        f.write(base64.b64decode(b64))
                    os.replace(tmp, path)
                    if ext == ".svg":
                        path = self._rasterize_svg(path) or ""
                    if path:
                        print(json.dumps({"type": "set_image", "context": ctx, "image": path}), flush=True)
                except Exception as e:
                    log("bad image:", e)
            elif image:
                print(json.dumps({"type": "set_image", "context": ctx, "image": image}), flush=True)
            else:
                print(json.dumps({"type": "set_image", "context": ctx, "image": ""}), flush=True)
            return
        if event == "setSettings":
            settings = settings_object(payload.get("settings", payload))
            if ctx:
                self.settings[ctx] = settings
                self._save_settings()
                # Keep the host's key settings in sync so a later will_appear
                # cannot overwrite the plugin's persisted values with stale JSON.
                print(json.dumps({
                    "type": "set_settings",
                    "context": ctx,
                    "settings_json": json.dumps(settings, separators=(",", ":")),
                }), flush=True)
            return
        if event == "getSettings":
            self.reply_settings(ctx)
            return
        if event == "setGlobalSettings":
            data = payload.get("settings") if isinstance(payload, dict) and isinstance(payload.get("settings"), dict) else payload
            self.globals = settings_object(data)
            self._save_globals()
            return
        if event == "getGlobalSettings":
            self.to_plugin({"event": "didReceiveGlobalSettings", "payload": {"settings": self.globals}})
            return
        if event == "logMessage":
            text = payload.get("message", "")
            print(json.dumps({"type": "log", "message": f"[{self.plugin_uuid}] {text}"}), flush=True)
            return
        if event == "openUrl":
            url = payload.get("url")
            if isinstance(url, str) and url:
                subprocess.Popen(["xdg-open", url], stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        # showAlert, showOk, setState, setFeedback, sendToPropertyInspector and
        # friends are accepted and ignored for now.

    def _coords(self, ctx):
        try:
            idx = int(str(ctx).rsplit("/", 1)[-1].split("#", 1)[0])
        except Exception:
            idx = 0
        cols = max(1, self.device_cols)
        return {"column": idx % cols, "row": idx // cols}

    def host_message(self, msg):
        kind = msg.get("type")
        if msg.get("cols"): self.device_cols = max(1, int(msg["cols"]))
        if msg.get("rows"): self.device_rows = max(1, int(msg["rows"]))
        if kind == "hello":
            return
        ctx = msg.get("context", "")
        action = msg.get("action", "")
        settings = settings_object(msg.get("settings"))
        raw = msg.get("settings_json")
        if kind in ("will_appear", "set_settings") and isinstance(raw, str) and raw.strip():
            try:
                parsed = json.loads(raw)
            except Exception:
                parsed = None
            if isinstance(parsed, dict):
                settings = parsed
                if ctx:
                    self.settings[ctx] = parsed
                    self._save_settings()
        base = {
            "action": action,
            "context": ctx,
            "device": "starkad",
            "payload": {"settings": settings, "coordinates": self._coords(ctx),
                        "state": self.states.get(ctx, 0), "isInMultiAction": False, "controller": "Keypad"},
        }
        if kind in ("key_down", "key_up") and not settings and ctx in self.settings:
            base["payload"]["settings"] = self.settings[ctx]
        if kind == "will_appear":
            self.contexts[ctx] = action
            # Persisted settings win: the plugin is the source of truth for
            # values it wrote with setSettings, and the host's copy may be
            # older than the last session.
            if ctx in self.settings and self.settings[ctx]:
                settings = self.settings[ctx]
                base["payload"]["settings"] = settings
            else:
                self.settings[ctx] = settings
                self._save_settings()
            self.to_plugin({"event": "willAppear", **base})
        elif kind == "will_disappear":
            self.to_plugin({"event": "willDisappear", **base})
            self.contexts.pop(ctx, None)
        elif kind == "set_settings":
            if ctx and isinstance(settings, dict):
                self.settings[ctx] = settings
                self._save_settings()
            self.reply_settings(ctx)
        elif kind in ("key_down", "key_up"):
            self.to_plugin({"event": "keyDown" if kind == "key_down" else "keyUp", **base})

    # -- sockets ----------------------------------------------------------
    def handle_ws_data(self, data):
        if len(self.rx) + len(data) > MAX_RX_BUFFER:
            log("websocket input buffer exceeded")
            self.closed = True
            return
        self.rx.extend(data)
        try:
            frames = take_frames(self.rx)
        except ValueError as exc:
            log("invalid websocket frame:", exc)
            self.closed = True
            return
        for opcode, payload, fin in frames:
            if opcode == 0x0:
                if len(self.frag_payload) + len(payload) > MAX_FRAME:
                    log("fragmented websocket message too large")
                    self.closed = True
                    return
                self.frag_payload += payload
                if fin:
                    opcode = self.frag_opcode or 0x1
                    payload = self.frag_payload
                    self.frag_opcode = None
                    self.frag_payload = b""
                else:
                    continue
            elif not fin:
                self.frag_opcode = opcode
                self.frag_payload = payload
                continue
            if opcode == 0x8:
                self.closed = True
                return
            if opcode == 0x9:
                self._send_raw(ws_control(0xA, payload))
                continue
            if opcode not in (0x1, 0x2):
                continue
            try:
                msg = json.loads(payload.decode("utf-8"))
            except Exception as e:
                log("bad plugin json:", e)
                continue
            if not isinstance(msg, dict):
                log("ignoring non-object plugin message")
                continue
            if DEBUG:
                log("from plugin:", msg.get("event"))
            try:
                self.from_plugin(msg)
            except Exception as exc:
                log("plugin dispatch failed:", exc)

    def handle_stdin(self, chunk):
        if len(self.stdin_buf) + len(chunk) > MAX_STDIN_LINE:
            log("stdin line exceeded protocol limit")
            self.closed = True
            return
        self.stdin_buf += chunk
        while b"\n" in self.stdin_buf:
            line, self.stdin_buf = self.stdin_buf.split(b"\n", 1)
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line.decode("utf-8"))
            except Exception:
                continue
            if not isinstance(msg, dict):
                continue
            try:
                self.host_message(msg)
            except Exception as exc:
                log("host dispatch failed:", exc)
            self.flush_outbox()

    def run(self):
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        self.port = srv.getsockname()[1]
        conn = None
        try:
            if not self.start_plugin():
                return 1
            srv.settimeout(20)
            conn, _ = srv.accept()
            conn.settimeout(10)
            ws_handshake(conn)
            conn.settimeout(None)
            self.conn = conn
            log("plugin connected on port", self.port)
            stdin_fd = sys.stdin.fileno()
            while not self.closed:
                try:
                    readable, _, _ = select.select([conn, stdin_fd], [], [], 1.0)
                except (OSError, ValueError):
                    break
                if stdin_fd in readable:
                    try:
                        chunk = os.read(stdin_fd, 65536)
                    except OSError:
                        break
                    if not chunk:
                        break
                    self.handle_stdin(chunk)
                if conn in readable:
                    try:
                        data = conn.recv(65536)
                    except OSError as e:
                        log("recv failed:", e)
                        break
                    if not data:
                        break
                    self.handle_ws_data(data)
            return 0
        except Exception as exc:
            log("bridge failed:", exc)
            return 1
        finally:
            try:
                srv.close()
            except OSError:
                pass
            if conn is not None:
                try:
                    conn.close()
                except OSError:
                    pass
            self.conn = None
            self.stop_plugin()
            log("bridge stopped")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: elgato_bridge.py <plugin.sdPlugin dir>", file=sys.stderr)
        sys.exit(2)
    sys.exit(Bridge(sys.argv[1]).run())
