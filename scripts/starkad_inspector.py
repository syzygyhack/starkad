#!/usr/bin/env python3
"""Open a Starkad plugin inspector in a small WebKit window.

This is intentionally optional: distributions that do not have python3-gi and
WebKitGTK fall back to the user's default browser. The host only passes the
localhost URL issued by the Elgato bridge.
"""

import html
import os
import subprocess
import sys
import tempfile
import traceback
import urllib.parse

LOG_PATH = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "starkad", "inspector_helper.log")


def log(message):
    try:
        os.makedirs(os.path.dirname(LOG_PATH), mode=0o700, exist_ok=True)
        fd = os.open(LOG_PATH, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            f.write(message + "\n")
    except OSError:
        pass


def redact_url(url):
    parsed = urllib.parse.urlsplit(url)
    pairs = urllib.parse.parse_qsl(parsed.query, keep_blank_values=True)
    safe = [(key, "***" if key == "token" else value) for key, value in pairs]
    query = urllib.parse.urlencode(safe, doseq=True)
    return urllib.parse.urlunsplit((parsed.scheme, parsed.netloc, parsed.path, query, parsed.fragment))

# NVIDIA/X11 WebKitGTK can fail to create a DMA-BUF renderer and leave the
# window blank or absent. The software path is slower but reliable for a small
# settings inspector; users can override this explicitly.
os.environ.setdefault("WEBKIT_DISABLE_DMABUF_RENDERER", "1")


def fallback(url):
    # Do not hand a token-bearing URL to xdg-open in argv: another local
    # account can read it from /proc. Open a private redirect document instead;
    # its only process argument is the temporary file path.
    path = ""
    try:
        cache = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
        directory = os.path.join(cache, "starkad")
        os.makedirs(directory, mode=0o700, exist_ok=True)
        fd, path = tempfile.mkstemp(prefix="inspector-redirect-", suffix=".html", dir=directory)
        os.fchmod(fd, 0o600)
        target = html.escape(url, quote=True)
        document = (
            "<!doctype html><meta charset=\"utf-8\">"
            f"<meta http-equiv=\"refresh\" content=\"0;url={target}\">"
            f"<p>Opening <a href=\"{target}\">plugin inspector</a>…</p>"
        )
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(document)
        subprocess.Popen(
            ["xdg-open", path],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        # Remove the redirect after the browser has had time to read it.
        subprocess.Popen(
            ["/bin/sh", "-c", "sleep 30; rm -f -- \"$1\"", "_", path],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return 0
    except OSError:
        if path:
            try:
                os.unlink(path)
            except OSError:
                pass
        return 3


def main(argv):
    args = argv[1:]
    stdin_mode = bool(args and args[0] == "--stdin")
    if stdin_mode:
        args = args[1:]
        if not args:
            parent_pid = None
        elif len(args) == 2 and args[0] == "--parent":
            try:
                parent_pid = int(args[1])
            except ValueError:
                return 2
        else:
            return 2
        url = sys.stdin.readline().rstrip("\r\n")
        if not url:
            return 2
    else:
        if len(args) not in (1, 3) or (len(args) == 3 and args[1] != "--parent"):
            return 2
        url = args[0]
        parent_pid = None
        if len(args) == 3:
            try:
                parent_pid = int(args[2])
            except ValueError:
                return 2
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "http" or parsed.hostname not in ("127.0.0.1", "localhost"):
        return 2

    log("start url=%s parent=%r" % (redact_url(url), parent_pid))
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("WebKit2", "4.1")
        from gi.repository import GLib, Gtk, WebKit2
    except Exception as exc:
        log("gi unavailable: %r" % (exc,))
        return fallback(url)

    try:
        closed_by_user = {"value": False}
        window = Gtk.Window(title="Plugin Inspector")
        window.set_default_size(760, 620)
        window.set_position(Gtk.WindowPosition.CENTER)
        window.set_icon_name("starkad")
        view = WebKit2.WebView()
        window.add(view)
        window.connect("destroy", Gtk.main_quit)

        def on_delete(_window, _event):
            closed_by_user["value"] = True
            return False

        window.connect("delete-event", on_delete)
        view.connect("close", lambda _view: window.close())
        view.load_uri(url)
        window.show_all()
        log("window shown parent=%r" % (parent_pid,))

        def parent_alive():
            if parent_pid is None:
                return True
            try:
                os.kill(parent_pid, 0)
                return True
            except OSError:
                window.destroy()
                return False

        if parent_pid is not None:
            GLib.timeout_add_seconds(1, parent_alive)
    except Exception:
        log("window init failed: %s" % traceback.format_exc())
        return fallback(url)
    try:
        Gtk.main()
    except Exception:
        log("gtk exception: %s" % traceback.format_exc())
        return fallback(url)
    log("gtk exited user=%r" % (closed_by_user["value"],))
    # If the window disappeared without the user closing it, keep the browser
    # fallback meaningful instead of leaving a silent no-op.
    if not closed_by_user["value"] and parent_alive():
        log("unexpected window exit; falling back to browser")
        return fallback(url)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
