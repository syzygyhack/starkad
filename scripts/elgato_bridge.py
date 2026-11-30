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
import http.server
import json
import mimetypes
import os
import posixpath
import re
import re
import secrets
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
MAX_HANDSHAKE = 16 * 1024
MAX_FRAME = 1024 * 1024
MAX_RX_BUFFER = 2 * MAX_FRAME
MAX_STDIN_LINE = 1024 * 1024
MAX_SETTINGS_JSON = 64 * 1024
MAX_OUTBOX = 256
MAX_INSPECTOR_CONNECTIONS = 16
INSPECTOR_AUTH_TIMEOUT = 10.0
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


def redact_inspector_secrets(text):
    """Remove bearer tokens from query strings and inspector asset paths."""
    text = re.sub(r"(token=)[^&\s]+", r"\1***", text)
    text = re.sub(r"(/inspector/)[^/\s?]+", r"\1***", text)
    return text


def log(*args):
    line = "[elgato-bridge] " + " ".join(str(a) for a in args)
    line = redact_inspector_secrets(line)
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
    ws_accept(conn, key)


def ws_accept(conn, key):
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


class PI_Client:
    """One browser property-inspector WebSocket."""

    def __init__(self, conn, context, action):
        self.conn = conn
        self.context = context
        self.action = action
        self.send_lock = threading.Lock()
        self.alive = True
        self.registered = False
        self.inspector_id = ""
        self.generation = 0

    def send_raw(self, data):
        if not self.alive:
            return False
        with self.send_lock:
            if not self.alive:
                return False
            try:
                sent = 0
                while sent < len(data):
                    # MSG_DONTWAIT avoids changing the shared socket's receive
                    # mode; a browser that stopped reading is retired instead of
                    # blocking the bridge loop.
                    n = self.conn.send(data[sent:], socket.MSG_DONTWAIT)
                    if n <= 0:
                        raise OSError("short websocket write")
                    sent += n
                return True
            except OSError:
                self.alive = False
                try:
                    # Wake the inspector's blocking recv so its thread exits and
                    # removes the client instead of leaking a stalled socket.
                    self.conn.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass
                return False

    def send(self, message):
        return self.send_raw(ws_frame(message))

    def close(self):
        self.alive = False
        self.registered = False
        try:
            # Wake a thread blocked in recv; closing alone may not interrupt it.
            self.conn.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            self.conn.close()
        except OSError:
            pass


class InspectorHandler(http.server.BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        # Bound the HTTP request-line/header read as well as WebSocket auth;
        # an idle socket must not pin a request thread.
        self.connection.settimeout(INSPECTOR_AUTH_TIMEOUT)

    def log_message(self, fmt, *args):
        if DEBUG:
            log("inspector:", fmt % args)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        if self.headers.get("Upgrade", "").lower() == "websocket":
            key = self.headers.get("Sec-WebSocket-Key", "")
            if not key:
                self.send_error(400, "missing websocket key")
                return
            try:
                ws_accept(self.connection, key)
                self.server.bridge.serve_pi(self.connection, query)
            except Exception as exc:
                log("inspector websocket failed:", exc)
            self.close_connection = True
            return
        self.server.bridge.serve_inspector_asset(self, parsed.path, query)


class InspectorServer(http.server.ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, address, bridge):
        self.bridge = bridge
        self._active = 0
        self._active_lock = threading.Lock()
        super().__init__(address, InspectorHandler)

    def process_request(self, request, client_address):
        with self._active_lock:
            if self._active >= MAX_INSPECTOR_CONNECTIONS:
                self.shutdown_request(request)
                return
            self._active += 1
        super().process_request(request, client_address)

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            with self._active_lock:
                self._active = max(0, self._active - 1)


class Bridge:
    def __init__(self, plugin_dir):
        self.plugin_dir = os.path.realpath(plugin_dir)
        self.manifest = self._load_manifest()
        self.plugin_uuid = self.manifest.get("UUID") or "com.starkad.plugin"
        if not re.fullmatch(r"[A-Za-z0-9._-]{1,128}", str(self.plugin_uuid)) or self.plugin_uuid in (".", ".."):
            log("invalid plugin UUID; using fallback")
            self.plugin_uuid = "com.starkad.plugin"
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
        self.settings_actions = self._load_settings_actions()
        self.globals = self._load_globals()
        self.globals_lock = threading.Lock()
        self.settings_lock = threading.RLock()
        self.closed = False
        self.stdin_buf = b""
        self.send_lock = threading.Lock()
        self.pi_clients = []
        self.pi_lock = threading.Lock()
        self.inspector_server = None
        self.inspector_thread = None
        self.inspector_url = ""
        self.inspector_token = secrets.token_urlsafe(18)
        self.inspector_sessions = {}
        self.context_generation = {}
        self.state_images = {}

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
        candidate = os.path.realpath(os.path.join(self.plugin_dir, code))
        try:
            if os.path.commonpath([candidate, self.plugin_dir]) != self.plugin_dir:
                return ""
        except ValueError:
            return ""
        if os.path.isdir(candidate):
            return ""
        return candidate

    def _globals_path(self):
        return os.path.join(CONFIG_DIR, f"elgato_global_{self.plugin_uuid}.json")

    def _settings_actions_path(self):
        return os.path.join(CONFIG_DIR, f"elgato_settings_actions_{self.plugin_uuid}.json")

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
        with self.settings_lock:
            atomic_json(self._settings_path(), self.settings)

    def _load_settings_actions(self):
        try:
            with open(self._settings_actions_path(), "r", encoding="utf-8") as f:
                data = json.load(f)
                return data if isinstance(data, dict) else {}
        except Exception:
            return {}

    def _save_settings_actions(self):
        atomic_json(self._settings_actions_path(), self.settings_actions)

    def _load_globals(self):
        try:
            with open(self._globals_path(), "r", encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return {}

    def _save_globals(self):
        atomic_json(self._globals_path(), self.globals)

    def _set_globals(self, data):
        # Inspector and plugin threads can both write globals. Serialize the
        # assignment with the snapshot that is persisted so an older writer
        # cannot restore stale values.
        with self.globals_lock:
            self.globals = settings_object(data)
            self._save_globals()

    # -- process ----------------------------------------------------------
    @staticmethod
    def _socket_inodes(pid):
        """Return socket inode strings owned by a process, best effort."""
        inodes = set()
        try:
            fds = os.listdir(f"/proc/{pid}/fd")
        except OSError:
            return inodes
        for fd in fds:
            try:
                target = os.readlink(f"/proc/{pid}/fd/{fd}")
            except OSError:
                continue
            if target.startswith("socket:[") and target.endswith("]"):
                inodes.add(target[8:-1])
        return inodes

    @staticmethod
    def _tcp_connection_inodes(local_port, remote_port):
        """Find both endpoint inodes for a loopback TCP connection.

        /proc/net/tcp lists the server and client sides separately. The plugin
        owns the client-side socket, so match the port pair in either order.
        """
        inodes = set()
        for table in ("/proc/net/tcp", "/proc/net/tcp6"):
            try:
                with open(table, "r", encoding="ascii", errors="ignore") as f:
                    lines = f.readlines()[1:]
            except OSError:
                continue
            for line in lines:
                fields = line.split()
                if len(fields) < 10:
                    continue
                try:
                    local = fields[1].rsplit(":", 1)
                    remote = fields[2].rsplit(":", 1)
                    if len(local) != 2 or len(remote) != 2:
                        continue
                    lp, rp = int(local[1], 16), int(remote[1], 16)
                    if (lp == local_port and rp == remote_port) or (lp == remote_port and rp == local_port):
                        inodes.add(fields[9])
                except (ValueError, IndexError):
                    continue
        return inodes

    @staticmethod
    def _children_of(pid):
        """Direct child PIDs from Linux /proc, without third-party modules."""
        children = []
        try:
            tasks = os.listdir(f"/proc/{pid}/task")
        except OSError:
            return children
        for task in tasks:
            try:
                with open(f"/proc/{pid}/task/{task}/children", "r", encoding="ascii") as f:
                    children.extend(int(part) for part in f.read().split() if part.isdigit())
            except (OSError, ValueError):
                continue
        return children

    def _plugin_owns_connection(self, conn):
        """Verify a loopback peer belongs to the plugin process tree.

        Elgato plugins connect to a localhost port and do not have a way to
        present a bearer token. Matching the accepted TCP socket to a socket
        held by the child process prevents another local account from racing
        the plugin connection and reading or changing its settings.
        """
        if self.proc is None:
            return False
        try:
            peer = conn.getpeername()
        except OSError:
            return False
        if not isinstance(peer, tuple) or len(peer) < 2:
            return False
        inodes = self._tcp_connection_inodes(self.port, peer[1])
        if not inodes:
            return False
        pending = [self.proc.pid]
        seen = set()
        while pending:
            pid = pending.pop()
            if pid in seen:
                continue
            seen.add(pid)
            if inodes & self._socket_inodes(pid):
                return True
            pending.extend(self._children_of(pid))
        return False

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
            start_new_session=True,
        )
        log("plugin pid", self.proc.pid)
        return True

    def stop_plugin(self):
        if not self.proc:
            return
        # Plugins may spawn helper workers. They inherit the dedicated session
        # created by start_new_session; terminate, then unconditionally kill the
        # group so a helper that ignores SIGTERM cannot outlive its parent.
        pid = self.proc.pid
        try:
            os.killpg(pid, signal.SIGTERM)
        except Exception:
            try:
                self.proc.terminate()
            except Exception:
                pass
        try:
            self.proc.wait(timeout=2)
        except Exception:
            pass
        try:
            os.killpg(pid, signal.SIGKILL)
        except Exception:
            try:
                if self.proc.poll() is None:
                    self.proc.kill()
            except Exception:
                pass
        try:
            self.proc.wait(timeout=2)
        except Exception:
            pass

    # -- protocol translation --------------------------------------------
    def _send_raw(self, data):
        with self.send_lock:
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

    # -- property inspector -------------------------------------------------
    def _inspector_relpath(self, action):
        for entry in self.manifest.get("Actions") or []:
            if entry.get("UUID") == action:
                path = entry.get("PropertyInspectorPath")
                if isinstance(path, str) and path:
                    return path
        path = self.manifest.get("PropertyInspectorPath")
        return path if isinstance(path, str) else ""

    def _inspector_action_info(self, context, action):
        return {
            "action": action,
            "context": context,
            "device": "starkad",
            "payload": {
                "settings": self.settings.get(context, {}),
                "coordinates": self._coords(context),
                "state": self.states.get(context, 0),
                "isInMultiAction": False,
                "controller": "Keypad",
            },
        }

    def _inspector_plugin_info(self):
        return {
            "application": {"language": "en", "platform": "linux", "version": "6.5.0"},
            "plugin": {"version": self.manifest.get("Version", "0.0.0.0"), "uuid": self.plugin_uuid},
            "devicePixelRatio": 1,
            "colors": {},
            "devices": [{"id": "starkad", "name": "Starkad",
                         "size": {"columns": self.device_cols, "rows": self.device_rows},
                         "type": self.device_type}],
        }

    def _inspector_script(self, context, action, inspector_id):
        info_json = json.dumps(self._inspector_plugin_info(), separators=(",", ":")).replace("<", "\\u003c")
        action_json = json.dumps(self._inspector_action_info(context, action), separators=(",", ":")).replace("<", "\\u003c")
        # The Elgato PI contract passes info and actionInfo as JSON strings, not objects.
        info = json.dumps(info_json).replace("<", "\\u003c")
        action_info = json.dumps(action_json).replace("<", "\\u003c")
        return f"""
<script>
(function () {{
  const info = {info};
  const actionInfo = {action_info};
  function start() {{
    if (typeof connectElgatoStreamDeckSocket === "function") {{
      connectElgatoStreamDeckSocket(parseInt(location.port, 10), "{inspector_id}", "registerPropertyInspector", info, actionInfo);
    }}
  }}
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
}})();
</script>
"""

    def _bump_context_generation(self, context):
        if not context:
            return
        with self.pi_lock:
            self.context_generation[context] = self.context_generation.get(context, 0) + 1

    def _new_inspector_session(self, context, action):
        inspector_id = secrets.token_urlsafe(24)
        with self.pi_lock:
            generation = self.context_generation.get(context, 0)
            self.inspector_sessions[inspector_id] = (context, action, generation)
        return inspector_id

    def _inspector_url_path(self):
        return os.path.join(CACHE_DIR, f"elgato_inspector_{self.plugin_uuid}.url")

    def clear_inspector_url(self):
        try:
            os.unlink(self._inspector_url_path())
        except OSError:
            pass

    def start_inspector(self):
        self.clear_inspector_url()
        if not any(isinstance(a.get("PropertyInspectorPath"), str) and a.get("PropertyInspectorPath")
                   for a in self.manifest.get("Actions") or []) and not self._inspector_relpath(""):
            return
        try:
            server = InspectorServer(("127.0.0.1", 0), self)
            thread = threading.Thread(target=server.serve_forever, name="starkad-inspector", daemon=True)
            thread.start()
            port = server.server_address[1]
            self.inspector_server = server
            self.inspector_thread = thread
            self.inspector_url = f"http://127.0.0.1:{port}/inspector?token={self.inspector_token}"
            os.makedirs(CACHE_DIR, exist_ok=True)
            path = self._inspector_url_path()
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                f.write(self.inspector_url + "\n")
            os.chmod(path, 0o600)
            # The query token is a bearer credential for the inspector. Keep
            # it in the private URL file, never in diagnostic logs.
            log("property inspector listening on port", port)
        except Exception as exc:
            log("property inspector unavailable:", exc)
            self.inspector_url = ""

    def stop_inspector(self):
        if self.inspector_server is not None:
            try:
                self.inspector_server.shutdown()
                self.inspector_server.server_close()
            except Exception:
                pass
            self.inspector_server = None
        try:
            os.unlink(self._inspector_url_path())
        except OSError:
            pass

    def _resolve_inspector_file(self, relpath):
        root = os.path.realpath(self.plugin_dir)
        candidate = os.path.realpath(os.path.join(root, relpath))
        if candidate != root and not candidate.startswith(root + os.sep):
            return None
        if not os.path.isfile(candidate):
            return None
        return candidate

    def serve_inspector_asset(self, handler, raw_path, query):
        context = query.get("context", [""])[0]
        action = query.get("action", [""])[0]
        token_ok = query.get("token", [""])[0] == self.inspector_token
        inject = False
        if raw_path in ("/inspector", "/inspector/"):
            if not token_ok:
                handler.send_error(403, "invalid inspector token")
                return
            relpath = self._inspector_relpath(action)
            inject = True
        elif raw_path.startswith("/inspector/"):
            rest = urllib.parse.unquote(raw_path[len("/inspector/"):])
            prefix = self.inspector_token + "/"
            if rest.startswith(prefix):
                relpath = rest[len(prefix):]
            elif token_ok:
                relpath = rest
            else:
                handler.send_error(403, "invalid inspector token")
                return
        else:
            handler.send_error(404, "not found")
            return
        relpath = posixpath.normpath(relpath).lstrip("/")
        candidate = self._resolve_inspector_file(relpath)
        if candidate is None:
            handler.send_error(404, "inspector not found")
            return
        try:
            with open(candidate, "rb") as f:
                data = f.read()
        except OSError:
            handler.send_error(404, "inspector not found")
            return
        ctype = mimetypes.guess_type(candidate)[0] or "application/octet-stream"
        if inject and ctype.startswith("text/html"):
            base_dir = posixpath.dirname(relpath)
            base = f"/inspector/{self.inspector_token}/{base_dir}/" if base_dir else f"/inspector/{self.inspector_token}/"
            base_tag = f'<base href="{base}">'.encode("utf-8")
            inspector_id = self._new_inspector_session(context, action)
            script = self._inspector_script(context, action, inspector_id).encode("utf-8")
            lower = data.lower()
            head_start = lower.find(b"<head")
            if head_start >= 0:
                head_end = data.find(b">", head_start)
                if head_end >= 0:
                    data = data[:head_end + 1] + base_tag + data[head_end + 1:]
                else:
                    data = base_tag + data
            else:
                data = base_tag + data
            if b"</body>" in data:
                data = data.replace(b"</body>", script + b"</body>", 1)
            else:
                data += script
            ctype = "text/html; charset=utf-8"
        handler.send_response(200)
        handler.send_header("Content-Type", ctype)
        handler.send_header("Content-Length", str(len(data)))
        handler.send_header("Cache-Control", "no-store")
        handler.end_headers()
        try:
            handler.wfile.write(data)
        except OSError:
            pass

    def _invalidate_inspector_context(self, context):
        """Drop pending and live inspectors whose action binding changed."""
        if not context:
            return
        with self.pi_lock:
            for inspector_id, (ctx, _action, _generation) in list(self.inspector_sessions.items()):
                if ctx == context:
                    self.inspector_sessions.pop(inspector_id, None)
            clients = [c for c in self.pi_clients if c.context == context]
            for client in clients:
                client.registered = False
            self.context_generation[context] = self.context_generation.get(context, 0) + 1
        for client in clients:
            client.close()

    def _broadcast_pi(self, message, context=None):
        with self.pi_lock:
            clients = list(self.pi_clients)
        for client in clients:
            if not client.registered:
                continue
            if context is not None and client.context != context:
                continue
            client.send(message)

    def serve_pi(self, conn, query):
        # The browser connects to the bare bridge port, as an Elgato inspector
        # does. It is anonymous until registerPropertyInspector presents the
        # unguessable inspector ID embedded in the served HTML.
        client = PI_Client(conn, "", "")
        rx = bytearray()
        frag_opcode = None
        frag_payload = bytearray()
        # An unregistered socket must not hold a request thread forever. Drop
        # it if it never presents the inspector ID; authenticated clients can
        # idle for as long as their window is open.
        auth_deadline = time.monotonic() + INSPECTOR_AUTH_TIMEOUT
        conn.settimeout(INSPECTOR_AUTH_TIMEOUT)
        try:
            while client.alive and not self.closed:
                if not client.registered:
                    remaining = auth_deadline - time.monotonic()
                    if remaining <= 0:
                        break
                    conn.settimeout(min(INSPECTOR_AUTH_TIMEOUT, remaining))
                data = conn.recv(65536)
                if not data:
                    break
                rx.extend(data)
                if len(rx) > MAX_RX_BUFFER:
                    break
                try:
                    frames = take_frames(rx)
                except ValueError:
                    break
                for opcode, payload, fin in frames:
                    if opcode == 0x8:
                        return
                    if opcode == 0x9:
                        client.send_raw(ws_control(0xA, payload))
                        continue
                    if opcode == 0x0:
                        if frag_opcode is None:
                            continue
                        if len(frag_payload) + len(payload) > MAX_FRAME:
                            break
                        frag_payload.extend(payload)
                        if not fin:
                            continue
                        opcode = frag_opcode
                        payload = bytes(frag_payload)
                        frag_opcode = None
                        frag_payload = bytearray()
                    elif not fin:
                        if opcode not in (0x1, 0x2):
                            continue
                        frag_opcode = opcode
                        frag_payload = bytearray(payload)
                        continue
                    else:
                        if opcode not in (0x1, 0x2):
                            continue
                    if opcode not in (0x1, 0x2):
                        continue
                    try:
                        msg = json.loads(payload.decode("utf-8"))
                    except Exception:
                        continue
                    if isinstance(msg, dict):
                        self.handle_pi_message(client, msg)
                        if client.registered:
                            conn.settimeout(None)
        except OSError:
            pass
        finally:
            client.alive = False
            with self.pi_lock:
                if client in self.pi_clients:
                    self.pi_clients.remove(client)
                if client.inspector_id:
                    self.inspector_sessions.pop(client.inspector_id, None)
            if client.registered:
                self.to_plugin({"event": "propertyInspectorDidDisappear", "action": client.action,
                                "context": client.context, "device": "starkad"})
            client.close()

    def _send_pi_settings(self, client):
        client.send({
            "event": "didReceiveSettings", "action": client.action, "context": client.context,
            "device": "starkad", "payload": {
                "settings": self.settings.get(client.context, {}),
                "coordinates": self._coords(client.context),
                "state": self.states.get(client.context, 0),
                "isInMultiAction": False,
                "controller": "Keypad",
            },
        })

    def handle_pi_message(self, client, msg):
        event = msg.get("event")
        if event == "registerPropertyInspector":
            inspector_id = msg.get("uuid") or ""
            if not isinstance(inspector_id, str) or not inspector_id:
                return
            with self.pi_lock:
                session = self.inspector_sessions.pop(inspector_id, None)
                if session is None:
                    log("unknown property inspector id")
                    return
                context, action, generation = session
                # A missing context must not fall back to the requested action:
                # otherwise an inspector for a deleted key can re-register.
                valid = (self.context_generation.get(context, 0) == generation and
                         self.contexts.get(context) == action)
                if valid:
                    client.inspector_id = inspector_id
                    client.context = context
                    client.action = action
                    client.generation = generation
                    client.registered = True
                    if client not in self.pi_clients:
                        self.pi_clients.append(client)
            if not valid:
                self._invalidate_inspector_context(context)
                return
            self.to_plugin({"event": "propertyInspectorDidAppear", "action": client.action,
                            "context": client.context, "device": "starkad",
                            "payload": {"settings": self.settings.get(client.context, {})}})
            self._send_pi_settings(client)
            return
        invalid_context = ""
        with self.pi_lock:
            if not client.alive or not client.registered:
                return
            if client.generation != self.context_generation.get(client.context, 0):
                invalid_context = client.context
            else:
                context = client.context
        if invalid_context:
            self._invalidate_inspector_context(invalid_context)
            return
        payload = msg.get("payload")
        if payload is None:
            payload = {}
        if not isinstance(payload, dict):
            return
        if event == "didReceiveSettings":
            return
        if event == "setSettings":
            settings = settings_object(payload.get("settings", payload))
            if len(json.dumps(settings, separators=(",", ":"))) > MAX_SETTINGS_JSON:
                log("setSettings exceeds 64 KiB; update dropped")
                return
            if context:
                settings_message = None
                with self.pi_lock:
                    if not client.alive or not client.registered or client.generation != self.context_generation.get(context, 0):
                        valid = False
                    else:
                        valid = self.contexts.get(context) == client.action
                    if valid:
                        with self.settings_lock:
                            host_msg = self._settings_host_message(context, settings)
                            if host_msg is None:
                                return
                            self.settings[context] = settings
                            self.settings_actions[context] = client.action
                            self._save_settings()
                            self._save_settings_actions()
                            self._emit_host(host_msg)
                        settings_message = {"event": "didReceiveSettings", "action": client.action, "context": context,
                                            "device": "starkad", "payload": {"settings": settings,
                                            "coordinates": self._coords(context), "state": self.states.get(context, 0),
                                            "isInMultiAction": False, "controller": "Keypad"}}
                        self.to_plugin(settings_message)
                if not valid:
                    self._invalidate_inspector_context(context)
                    return
                client.send(settings_message)
            return
        if event == "getSettings":
            client.send({"event": "didReceiveSettings", "action": client.action, "context": context,
                         "device": "starkad", "payload": {"settings": self.settings.get(context, {}),
                         "coordinates": self._coords(context), "state": self.states.get(context, 0),
                         "isInMultiAction": False, "controller": "Keypad"}})
            return
        if event == "setGlobalSettings":
            self._set_globals(payload.get("settings", payload))
            with self.globals_lock:
                global_message = {"event": "didReceiveGlobalSettings", "payload": {"settings": dict(self.globals)}}
            self.to_plugin(global_message)
            self._broadcast_pi(global_message)
            return
        if event == "getGlobalSettings":
            with self.globals_lock:
                snapshot = dict(self.globals)
            client.send({"event": "didReceiveGlobalSettings", "payload": {"settings": snapshot}})
            return
        if event == "sendToPlugin":
            self.to_plugin({"event": "sendToPlugin", "action": client.action, "context": context,
                            "payload": payload})
            return
        if event == "openUrl":
            url = payload.get("url")
            if isinstance(url, str) and url:
                subprocess.Popen(["xdg-open", url], stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        if event == "logMessage":
            self._emit_host({"type": "log", "message": f"[{self.plugin_uuid}] {payload.get('message', '')}"})

    def _settings_host_message(self, ctx, settings):
        msg = {"type": "set_settings", "context": ctx,
               "settings_json": json.dumps(settings, separators=(",", ":"))}
        if len(json.dumps(msg, separators=(",", ":"))) + 1 > MAX_STDIN_LINE:
            log("rejected settings exceeding the host protocol line limit", ctx)
            return None
        return msg

    def _emit_host(self, message):
        print(json.dumps(message, separators=(",", ":")), flush=True)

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
            registered_uuid = msg.get("uuid") or payload.get("uuid") or ""
            if registered_uuid != self.plugin_uuid:
                log("rejected plugin registration with unexpected UUID")
                return
            self.registered = True
            log("plugin registered")
            self.flush_outbox()
            return
        if not self.registered:
            # The Elgato contract requires registerPlugin first. Ignoring
            # pre-registration traffic also blocks a local client from using
            # the plugin socket before its identity is established.
            return
        if event == "setTitle":
            title = " ".join(str(payload.get("title", "")).split())
            print(json.dumps({"type": "set_title", "context": ctx, "title": title}), flush=True)
            return
        if event == "setState":
            if ctx not in self.contexts:
                return
            try:
                state = int(payload.get("state", 0) or 0)
            except Exception:
                state = 0
            self.states[ctx] = state
            path = self.state_images.get(ctx, {}).get(state) or self._state_image(ctx, state)
            if path is not None:
                print(json.dumps({"type": "set_image", "context": ctx, "image": path}), flush=True)
            return
        if event == "setImage":
            if ctx not in self.contexts:
                return
            image = payload.get("image", "")
            try:
                state = int(payload.get("state", 0) or 0)
            except Exception:
                state = 0
            path = ""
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
                    digest = hashlib.sha1(f"{self.plugin_uuid}|{ctx}|{state}".encode()).hexdigest()[:16]
                    path = os.path.join(IMAGE_CACHE, f"{digest}{ext}")
                    tmp = path + ".tmp"
                    with open(tmp, "wb") as f:
                        f.write(base64.b64decode(b64))
                    os.replace(tmp, path)
                    if ext == ".svg":
                        path = self._rasterize_svg(path) or ""
                except Exception as e:
                    log("bad image:", e)
                    return
            elif isinstance(image, str):
                path = image
            # Cache by state so a later setState restores the right image; only
            # emit now when this is the state the key is currently showing.
            self.state_images.setdefault(ctx, {})[state] = path
            if state == self.states.get(ctx, 0):
                print(json.dumps({"type": "set_image", "context": ctx, "image": path}), flush=True)
            return
        if event == "setSettings":
            settings = settings_object(payload.get("settings", payload))
            if ctx:
                host_msg = self._settings_host_message(ctx, settings)
                if host_msg is None:
                    return
                with self.settings_lock:
                    self.settings[ctx] = settings
                    self.settings_actions[ctx] = self.contexts.get(ctx, "")
                    self._save_settings()
                    self._save_settings_actions()
                    # Keep the host's key settings in sync so a later will_appear
                    # cannot overwrite the plugin's persisted values with stale JSON.
                    self._emit_host(host_msg)
                self._broadcast_pi({"event": "didReceiveSettings", "action": self.contexts.get(ctx, ""),
                                    "context": ctx, "device": "starkad",
                                    "payload": {"settings": settings, "coordinates": self._coords(ctx),
                                                "state": self.states.get(ctx, 0), "isInMultiAction": False,
                                                "controller": "Keypad"}}, context=ctx)
            return
        if event == "getSettings":
            self.reply_settings(ctx)
            return
        if event == "setGlobalSettings":
            data = payload.get("settings") if isinstance(payload, dict) and isinstance(payload.get("settings"), dict) else payload
            self._set_globals(data)
            return
        if event == "getGlobalSettings":
            with self.globals_lock:
                snapshot = dict(self.globals)
            message = {"event": "didReceiveGlobalSettings", "payload": {"settings": snapshot}}
            self.to_plugin(message)
            self._broadcast_pi(message)
            return
        if event == "sendToPropertyInspector":
            self._broadcast_pi({"event": "sendToPropertyInspector",
                                "action": self.contexts.get(ctx, ""),
                                "context": ctx, "payload": payload}, context=ctx)
            return
        if event == "logMessage":
            text = payload.get("message", "")
            self._emit_host({"type": "log", "message": f"[{self.plugin_uuid}] {text}"})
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
                    with self.settings_lock:
                        self.settings[ctx] = parsed
                        self.settings_actions[ctx] = action
                        self._save_settings()
        in_multi = "#ks" in ctx or "#s" in ctx
        base = {
            "action": action,
            "context": ctx,
            "device": "starkad",
            "payload": {"settings": settings, "coordinates": self._coords(ctx),
                        "state": self.states.get(ctx, 0), "isInMultiAction": in_multi, "controller": "Keypad"},
        }
        if kind in ("key_down", "key_up") and not settings and ctx in self.settings:
            base["payload"]["settings"] = self.settings[ctx]
        if kind == "will_appear":
            old_action = self.contexts.get(ctx)
            if old_action is not None and old_action != action:
                self._invalidate_inspector_context(ctx)
            self.contexts[ctx] = action
            # Persisted settings win for the same action, but a replacement
            # action reusing this positional context must not inherit them.
            if self.settings_actions.get(ctx) != action:
                # No persisted ownership (legacy file) is not evidence that the
                # cached values belong to this action; drop them rather than
                # letting a replacement action inherit them.
                self.settings.pop(ctx, None)
            self.settings_actions[ctx] = action
            self._save_settings_actions()
            if ctx in self.settings and self.settings[ctx]:
                settings = self.settings[ctx]
                base["payload"]["settings"] = settings
            else:
                self.settings[ctx] = settings
                self._save_settings()
            self.to_plugin({"event": "willAppear", **base})
        elif kind == "will_disappear":
            if not action:
                action = self.contexts.get(ctx, "")
                base["action"] = action
            self._invalidate_inspector_context(ctx)
            self._bump_context_generation(ctx)
            self.to_plugin({"event": "willDisappear", **base})
            self.contexts.pop(ctx, None)
            # Do not let a later action reusing this positional context inherit
            # settings written by the action that just disappeared.
            self.settings.pop(ctx, None)
            self.settings_actions.pop(ctx, None)
            # A later action reusing this positional context must start at
            # state 0 rather than inheriting the disappearing action's state.
            self.states.pop(ctx, None)
            self.state_images.pop(ctx, None)
            self._save_settings_actions()
        elif kind == "set_settings":
            if ctx and isinstance(settings, dict):
                self.settings[ctx] = settings
                self.settings_actions[ctx] = action
                self._save_settings()
                self._save_settings_actions()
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
        # A read can contain several complete lines. Process those first and
        # apply the line limit only to the unterminated remainder; rejecting
        # the whole chunk would close the bridge on ordinary batched input.
        self.stdin_buf += chunk
        while b"\n" in self.stdin_buf:
            line, self.stdin_buf = self.stdin_buf.split(b"\n", 1)
            if len(line) > MAX_STDIN_LINE:
                log("stdin line exceeded protocol limit")
                self.closed = True
                return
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
        if len(self.stdin_buf) > MAX_STDIN_LINE:
            log("stdin line exceeded protocol limit")
            self.closed = True

    def _on_signal(self, signum, frame):
        # The host terminates the bridge's process group. Exit the loop so the
        # finally block can run plugin cleanup and group SIGKILL.
        self.closed = True

    def run(self):
        signal.signal(signal.SIGTERM, self._on_signal)
        signal.signal(signal.SIGINT, self._on_signal)
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        self.port = srv.getsockname()[1]
        conn = None
        try:
            # Remove a URL left by an unclean previous bridge before the host
            # can treat it as live while this process is still starting.
            self.clear_inspector_url()
            if not self.start_plugin():
                return 1
            srv.listen(4)
            deadline = time.monotonic() + 20.0
            while time.monotonic() < deadline:
                srv.settimeout(max(0.1, deadline - time.monotonic()))
                try:
                    candidate, _ = srv.accept()
                except socket.timeout:
                    break
                if self._plugin_owns_connection(candidate):
                    conn = candidate
                    break
                log("rejected unauthenticated plugin connection")
                try:
                    candidate.close()
                except OSError:
                    pass
            if conn is None:
                log("plugin did not connect from the expected process")
                return 1
            srv.close()
            conn.settimeout(10)
            ws_handshake(conn)
            conn.settimeout(None)
            self.conn = conn
            # Do not publish an inspector URL until the plugin has actually
            # connected; a missing CodePath would otherwise flash a dead button.
            self.start_inspector()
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
            self.stop_inspector()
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
